"""Exercise the signed bundle, actual generated shell handlers and JS observer in an isolated HOME."""
import json, os, pathlib, subprocess, tempfile, time

bundle = pathlib.Path('build/Agent Island.app/Contents').resolve()
cli = bundle / 'MacOS/NotchIsland'
with tempfile.TemporaryDirectory(dir='/tmp') as home:
    env = dict(os.environ, HOME=home, ISLAND_TEST='1', DSH_PROFILE='desktop')
    env.pop('NOTCH_ISLAND_SOCKET', None)
    link = pathlib.Path(home)/'.notch-island/bin/notch-island-hook'
    link.parent.mkdir(parents=True)
    link.symlink_to(bundle / 'Helpers/notch-island-hook')
    subprocess.run([cli, '--connect', 'antigravity'], env=env, check=True)
    config = json.loads((pathlib.Path(home)/'.gemini/config/hooks.json').read_text())['agent-island']
    def emit(event):
        group = config[event][0]
        cmd = group.get('hooks',[group])[0]['command']
        data = dict(conversationId='demo',workspacePaths=['/tmp/demo'],toolCall=dict(id='a',name='ask_question'))
        t = time.perf_counter()
        result = subprocess.run(['/bin/sh','-c',cmd], input=json.dumps(data).encode(), env=env, capture_output=True, timeout=3, check=True)
        assert not result.stdout and not result.stderr
        return (time.perf_counter()-t)*1000
    def dsh(event):
        module = (bundle/'Resources/integrations/dsh-agent-island/index.js').as_uri()
        script = f'''import {{apply}} from {json.dumps(module)};
        const h = {{}}; apply({{on(k,v){{h[k]=v}}}});
        h[{json.dumps(event)}]({{header:{{id:'demo',cwd:'/tmp/demo'}}}});
        await new Promise(resolve=>setTimeout(resolve,40));'''
        subprocess.run(['node','--input-type=module','-e',script], env=env, check=True)
    timings = sorted(emit('PreToolUse') for _ in range(100))
    print('Offline shell ms p50/p95/max:', *(round(timings[i],3) for i in [49,94,99]))
    subprocess.run([link],env=env,input=b'',check=True)
    app = subprocess.Popen([cli,'--measure'],stdout=subprocess.PIPE,env=env,text=True)
    def sample(expected):
        line = app.stdout.readline().strip()
        print(line,flush=True)
        assert line.endswith(expected), line
        return float(line.split()[3])
    try:
        sample('false [0, 0, 0]')
        dsh('session/created')
        for event in ['SessionStart', 'PreInvocation', 'PreToolUse']:
            emit(event); time.sleep(.03)
        sample('true [1, 1, 0]')
        dsh('session/disposed')
        emit('PostToolUse'); time.sleep(.03); emit('PostInvocation'); time.sleep(.03)
        subprocess.run([link,'--agent','antigravity','--event','session_end'],env=env,input=b'{"conversationId":"demo"}',check=True)
        t0 = sample('false [0, 0, 0]')
        t1 = sample('false [0, 0, 0]')
        print(f'Idle CPU: {(t1-t0)*25:.3f}%')
        assert app.wait(timeout=3) == 0
    finally:
        if app.poll() is None: app.terminate(); app.wait(timeout=3)
