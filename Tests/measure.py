"""Exercise debug-only functional output and release performance in isolated temporary HOMEs.

Debug build: real generated shell handlers + packaged DSH plugin -> counts / DSH empty session.
Release bundle: real generated shell activity + external CPU/RSS sampling (no DEBUG output wait).
Every wait is bounded and every child process is terminated in finally.
"""
import contextlib, ctypes, json, os, pathlib, secrets, select, shlex, shutil, subprocess, tempfile, time


@contextlib.contextmanager
def short_temp_home():
    # Keep HOME short enough for macOS sockaddr_un (< 104 bytes) even when TMPDIR
    # itself is a deep sandbox directory. Prefer /tmp, then shrink the name under TMPDIR.
    suffix = '/.notch-island/run/island.sock'
    candidates = []
    for base in ('/tmp', '/private/tmp', tempfile.gettempdir()):
        if base and base not in candidates and os.path.isdir(base):
            candidates.append(base)
    alphabet = 'abcdefghijklmnopqrstuvwxyz0123456789'
    path = None
    for base in candidates:
        budget = 103 - len(base) - 1 - len(suffix)
        if budget < 1:
            continue
        blocked = False
        for length in range(min(budget, 8), 0, -1):
            if blocked:
                break
            for _ in range(50):
                candidate = os.path.join(base, ''.join(secrets.choice(alphabet) for _ in range(length)))
                try:
                    os.mkdir(candidate, 0o700)
                except FileExistsError:
                    continue
                except OSError:
                    blocked = True
                    break
                if len(os.path.join(candidate, suffix)) >= 104:
                    os.rmdir(candidate)
                    continue
                path = candidate
                break
            if path:
                break
        if path:
            break
    if path is None:
        raise SystemExit('could not create a short temporary HOME for the isolated socket')
    try:
        yield path
    finally:
        shutil.rmtree(path, ignore_errors=True)

root = pathlib.Path(__file__).resolve().parent.parent
bundle = root / 'build/Agent Island.app/Contents'
if not bundle.is_dir():
    raise SystemExit('Missing build/Agent Island.app; run ./install.sh build first')
bundle_cli = bundle / 'MacOS/NotchIsland'

flags = shlex.split(os.environ.get('SWIFTPM_FLAGS', ''))


def build_debug():
    try:
        subprocess.run(['swift', 'build', '-q', *flags], cwd=root, check=True,
                       capture_output=True, text=True, timeout=180)
        bin_path = pathlib.Path(subprocess.check_output(
            ['swift', 'build', '--show-bin-path', *flags], cwd=root, text=True, timeout=30).strip())
        return bin_path / 'NotchIsland'
    except subprocess.CalledProcessError as error:
        message = (error.stdout or '') + (error.stderr or '')
        if not any(marker in message for marker in
                   ['Unexpected build state', 'Operation not permitted', 'output-file-map.json', 'CreateBuildDescription']):
            raise SystemExit(message or str(error))
        # Restricted sandboxes can block SwiftPM cache writes; compile debug directly.
        out = root / '.build/manual-debug'
        out.mkdir(parents=True, exist_ok=True)
        shared = [str(p) for p in sorted((root / 'Sources/Shared').glob('*.swift'))]
        app = [str(p) for p in sorted((root / 'Sources/App').glob('*.swift'))]
        subprocess.run(['swiftc', '-Onone', '-g', '-D', 'DEBUG', '-package-name', 'island',
                        '-module-name', 'Shared', '-emit-library', '-static', '-emit-module',
                        '-emit-module-path', str(out / 'Shared.swiftmodule'), *shared,
                        '-o', str(out / 'libShared.a')], cwd=root, check=True, timeout=180)
        subprocess.run(['swiftc', '-Onone', '-g', '-D', 'DEBUG', '-package-name', 'island',
                        '-module-name', 'NotchIsland', '-I', str(out), '-L', str(out), '-lShared',
                        *app, '-o', str(out / 'NotchIsland')], cwd=root, check=True, timeout=180)
        return out / 'NotchIsland'


debug_bin = build_debug()
if not debug_bin.is_file():
    raise SystemExit(f'Missing debug binary: {debug_bin}')


def stop(proc):
    if proc is None or proc.poll() is not None:
        return
    proc.terminate()
    try:
        proc.wait(timeout=3)
    except subprocess.TimeoutExpired:
        proc.kill()
        try:
            proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            pass


class Lines:
    def __init__(self, proc):
        self.fd = proc.stdout.fileno()
        self.buf = b''

    def readline(self, timeout, what):
        end = time.monotonic() + timeout
        while b'\n' not in self.buf:
            remaining = end - time.monotonic()
            if remaining <= 0:
                raise AssertionError(f'timed out waiting for {what}')
            ready, _, _ = select.select([self.fd], [], [], remaining)
            if not ready:
                raise AssertionError(f'timed out waiting for {what}')
            chunk = os.read(self.fd, 4096)
            if not chunk:
                raise AssertionError(f'process exited while waiting for {what}')
            self.buf += chunk
        line, self.buf = self.buf.split(b'\n', 1)
        return line.decode().strip()


def wait_socket(path, timeout=3.0):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        try:
            if pathlib.Path(path).is_socket():
                return
        except OSError:
            pass
        time.sleep(0.05)
    raise AssertionError(f'socket did not appear: {path}')


def prepare_home(home, env):
    link = pathlib.Path(home) / '.notch-island/bin/notch-island-hook'
    link.parent.mkdir(parents=True, exist_ok=True)
    link.symlink_to(bundle / 'Helpers/notch-island-hook')
    result = subprocess.run([str(bundle_cli), '--connect', 'antigravity'], env=env, capture_output=True, text=True, timeout=10, check=True)
    config = json.loads((pathlib.Path(home) / '.gemini/config/hooks.json').read_text())['agent-island']

    def emit(event, payload=None):
        group = config[event][0]
        cmd = group.get('hooks', [group])[0]['command']
        data = payload or dict(conversationId='demo', workspacePaths=['/tmp/demo'],
                               toolCall=dict(id='a', name='ask_question'))
        result = subprocess.run(['/bin/sh', '-c', cmd], input=json.dumps(data).encode(), env=env,
                                capture_output=True, timeout=3, check=True)
        assert not result.stdout and not result.stderr
        return link

    def script_for(id, actions, keep_alive=False):
        module = (bundle / 'Resources/integrations/dsh-agent-island/index.js').as_uri()
        tail = ("console.log('ready');\n"
                "process.stdin.resume();\n"
                "await new Promise(resolve=>process.stdin.once('end', resolve));\n"
                "h['session/disposed'](s);\n"
                "await new Promise(resolve=>setTimeout(resolve,100));\n") if keep_alive else \
               "await new Promise(resolve=>setTimeout(resolve,100));\n"
        return f'''import {{apply}} from {json.dumps(module)};
const h = {{}};
apply({{on(k,v){{h[k]=v}}, get(){{return {{get(){{}}}}}}}});
const s = {{header:{{id:{json.dumps(id)},cwd:'/tmp/demo'}}}};
{actions}
{tail}'''

    def dsh(id, actions):
        subprocess.run(['node', '--input-type=module', '-e', script_for(id, actions)],
                       env=env, check=True, timeout=4)

    def start_dsh(id, actions):
        proc = subprocess.Popen(['node', '--input-type=module', '-e', script_for(id, actions, keep_alive=True)],
                                env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                stderr=subprocess.DEVNULL, bufsize=0)
        ready, _, _ = select.select([proc.stdout.fileno()], [], [], 4)
        if not ready or proc.stdout.readline().strip() != b'ready':
            stop(proc)
            raise AssertionError('DSH activity sample did not become ready')
        return proc

    return emit, dsh, start_dsh, link


def stop_dsh(proc):
    if proc is None or proc.poll() is not None:
        return
    try:
        proc.stdin.close()
    except OSError:
        pass
    try:
        proc.wait(timeout=3)
    except subprocess.TimeoutExpired:
        stop(proc)


def debug_functional():
    with short_temp_home() as home:
        env = dict(os.environ, HOME=home, ISLAND_TEST='1', DSH_PROFILE='desktop')
        env.pop('NOTCH_ISLAND_SOCKET', None)
        emit, dsh, start_dsh, link = prepare_home(home, env)
        sock = pathlib.Path(home) / '.notch-island/run/island.sock'
        app = subprocess.Popen([str(debug_bin), '--measure'], env=env,
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, bufsize=0)
        lines = Lines(app)
        dsh_proc = None
        try:
            wait_socket(sock)
            # An empty DSH session that is disposed before any activity is not a task.
            dsh('empty', "h['session/created'](s); h['session/disposed'](s);")
            line = lines.readline(8, 'debug first sample')
            print(line, flush=True)
            assert line.endswith('false [0, 0, 0]'), line
            assert float(line.split()[3]) >= 0
            # Real generated shell handlers + packaged DSH plugin produce active cards:
            # one running DSH turn/tool and one pending Antigravity question.
            for event in ['SessionStart', 'PreInvocation', 'PreToolUse']:
                emit(event)
                time.sleep(0.03)
            dsh_proc = start_dsh('demo', "h['session/created'](s); h['session/event'](s,{type:'turn/start',data:{turn:1}}); h['session/event'](s,{type:'tool/call',data:{name:'bash'}});")
            line = lines.readline(8, 'debug active sample')
            print(line, flush=True)
            assert line.endswith('true [1, 1, 0]'), line
            # Clean up real activity, then observe idle CPU from the last 4 seconds.
            stop_dsh(dsh_proc); dsh_proc = None
            emit('PostToolUse')
            emit('PostInvocation')
            subprocess.run([str(link), '--agent', 'antigravity', '--event', 'session_end'],
                           env=env, input=b'{"conversationId":"demo"}', capture_output=True, timeout=3, check=True)
            line = lines.readline(8, 'debug idle sample 8s')
            print(line, flush=True)
            assert line.endswith('false [0, 0, 0]'), line
            cpu0 = float(line.split()[3])
            line = lines.readline(8, 'debug idle sample 12s')
            print(line, flush=True)
            assert line.endswith('false [0, 0, 0]'), line
            cpu1 = float(line.split()[3])
            print(f'Debug idle CPU: {(cpu1 - cpu0) * 25:.3f}%', flush=True)
            assert app.wait(timeout=4) == 0
        finally:
            stop_dsh(dsh_proc)
            stop(app)


class RUsageV2(ctypes.Structure):
    _fields_ = [
        ('ri_uuid', ctypes.c_uint8 * 16),
        ('ri_user_time', ctypes.c_uint64),
        ('ri_system_time', ctypes.c_uint64),
        ('ri_pkg_idle_wkups', ctypes.c_uint64),
        ('ri_interrupt_wkups', ctypes.c_uint64),
        ('ri_pageins', ctypes.c_uint64),
        ('ri_wired_size', ctypes.c_uint64),
        ('ri_resident_size', ctypes.c_uint64),
        ('ri_phys_footprint', ctypes.c_uint64),
        ('ri_proc_start_abstime', ctypes.c_uint64),
        ('ri_proc_exit_abstime', ctypes.c_uint64),
        ('ri_child_user_time', ctypes.c_uint64),
        ('ri_child_system_time', ctypes.c_uint64),
        ('ri_child_pkg_idle_wkups', ctypes.c_uint64),
        ('ri_child_interrupt_wkups', ctypes.c_uint64),
        ('ri_child_pageins', ctypes.c_uint64),
        ('ri_child_elapsed_abstime', ctypes.c_uint64),
        ('ri_diskio_bytesread', ctypes.c_uint64),
        ('ri_diskio_byteswritten', ctypes.c_uint64),
    ]


_libproc = ctypes.CDLL('/usr/lib/libSystem.B.dylib')
_libproc.proc_pid_rusage.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.c_void_p]
_libproc.proc_pid_rusage.restype = ctypes.c_int


def proc_stats(pid):
    info = RUsageV2()
    result = _libproc.proc_pid_rusage(pid, 2, ctypes.byref(info))
    assert result == 0, f'proc_pid_rusage failed for {pid}'
    seconds = (info.ri_user_time + info.ri_system_time) / 1e9
    return seconds, info.ri_resident_size / 1048576.0, info.ri_phys_footprint / 1048576.0


def release_performance():
    with short_temp_home() as home:
        env = dict(os.environ, HOME=home, ISLAND_TEST='1', DSH_PROFILE='desktop')
        env.pop('NOTCH_ISLAND_SOCKET', None)
        emit, _, _, link = prepare_home(home, env)
        sock = pathlib.Path(home) / '.notch-island/run/island.sock'
        # Release binary has no DEBUG --measure output; sample it externally instead.
        app = subprocess.Popen([str(bundle_cli)], env=env,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            wait_socket(sock)
            emit('SessionStart')
            emit('PreInvocation')
            subprocess.run([str(link), '--agent', 'antigravity', '--event', 'session_end'],
                           env=env, input=b'{"conversationId":"demo"}', capture_output=True, timeout=3, check=True)
            time.sleep(0.5)
            cpu0, _, _ = proc_stats(app.pid)
            time.sleep(4.0)
            assert app.poll() is None, 'release app exited early'
            cpu1, rss, phys = proc_stats(app.pid)
            delta_ms = max(0.0, (cpu1 - cpu0) * 1000.0)
            percent = (cpu1 - cpu0) * 25.0
            print(f'Release idle CPU: {delta_ms:.3f} ms over 4s ({percent:.3f}%), RSS: {rss:.2f} MB, phys: {phys:.2f} MB', flush=True)
            assert percent < 5.0, f'release idle CPU too high: {percent:.3f}%'
            assert rss > 0 and phys > 0
        finally:
            stop(app)


debug_functional()
release_performance()
print('Debug functional and release performance checks passed')
