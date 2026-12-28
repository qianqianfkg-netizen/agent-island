import atexit, json, os, shutil, socket, subprocess, sys, tempfile, time

# Standalone runs must never touch the real HOME, user config, system settings or a
# real host. Always force a temporary HOME and an isolated short Socket path.
_root = None
for _base in [os.environ.get('TMPDIR', '').rstrip('/'), '/tmp']:
    if not _base or not os.path.isdir(_base):
        continue
    try:
        _root = tempfile.mkdtemp(prefix='island-check.', dir=_base)
    except OSError:
        continue
    break
assert _root, 'could not create an isolated temporary HOME'
_sock = None
for _base in [os.environ.get('TMPDIR', '').rstrip('/'), '/tmp']:
    if not _base or not os.path.isdir(_base):
        continue
    _candidates = [_base]
    if _base.startswith('/private/') and os.path.isdir(_base[8:]):
        _candidates.insert(0, _base[8:])
    for _b in _candidates:
        for _ in range(8):
            _candidate = os.path.join(_b, 'island-check.' + os.urandom(1).hex() + '.sock')
            if len(_candidate) >= 104:
                continue
            try:
                _fd = os.open(_candidate, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
            except OSError:
                continue
            os.close(_fd)
            os.unlink(_candidate)
            _sock = _candidate
            break
        if _sock:
            break
    if _sock:
        break
assert _sock, 'could not create an isolated temporary Socket'
def _cleanup():
    shutil.rmtree(_root, ignore_errors=True)
    for leftover in (_sock, _sock + '.lock'):
        try:
            os.unlink(leftover)
        except OSError:
            pass
atexit.register(_cleanup)
os.environ['HOME'] = _root
path = _sock
os.environ['NOTCH_ISLAND_SOCKET'] = path
assert '/island-check.' in path and path.endswith('.sock')
def run(data, *args):
    start = time.perf_counter_ns()
    result = subprocess.run([sys.argv[1], *args], input=json.dumps(data).encode(), capture_output=True, timeout=3, check=True)
    assert not result.stdout and not result.stderr
    return (time.perf_counter_ns()-start) / 1e6

data = dict(conversationId='abc', workspacePaths=['/tmp/a'], hookEventName='PreToolUse', toolCall=dict(name='run_command', id='1',args={'CommandLine':'git SECRET'}))
print('First launch, ms:',run(data))
def show(label, values):
    values.sort()
    print(label,'ms p50/p95/max:',*(round(values[i],3) for i in [len(values)//2, int(len(values)*.95)-1,-1]),'above 5ms:',sum(x>5 for x in values))
show('disconnected', [run(data) for _ in range(100)])
def open_input():
    return subprocess.Popen([sys.argv[1]], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)

def disconnected():
    # Do not close stdin: a probe that reads before connecting would wait 150 ms.
    with open_input() as proc:
        assert proc.wait(timeout=0.1) == 0
        assert not proc.stdout.read() and not proc.stderr.read()

disconnected()
with socket.socket(socket.AF_UNIX) as server:
    server.bind(path); server.listen(); server.settimeout(1)
    def receive(payload, expected, *args, **fields):
        duration = run(payload, *args)
        with server.accept()[0] as c:
            line = c.makefile('rb').read()
            assert line.endswith(b'\n') and line.count(b'\n') == 1 and b'SECRET' not in line
            e = json.loads(line)
            assert e['event'] == expected and e['v'] == 1 and e['pid'] > 1, e
            for key, value in fields.items(): assert e.get(key) == value, e
            if e['agent']=='antigravity':
                expected_session = fields.get('session_id', 'antigravity:abc')
                assert e['session_id']==expected_session and e['workspace']=='/tmp/a', e
        return duration
    for name, kind in [('SessionStart','session_start'),('PreInvocation','working'),('PreToolUse','tool_start'),('PostToolUse','tool_end'),('PostInvocation','working'),('Stop','done')]:
        receive(data,kind,'--agent','antigravity','--event',name)
    receive(dict(data,cwd='/tmp',workspacePaths=['','/tmp/a'],conversationTitle='检查状态\nSECRET'), 'tool_start',title='检查状态')
    receive(dict(data,terminationReason='ERROR'), 'error','--event','Stop')
    receive(dict(data,error='API_TOKEN=SECRET'), 'error','--event','Stop')
    for name in ['PostToolUse', 'AfterTool', 'PostToolUseFailure']:
        receive(dict(data,error={'message':'SECRET'}), 'tool_end','--event',name,summary='工具执行失败')
    receive(data, 'tool_end', '--event', 'PostToolUseFailure', summary='工具执行失败')
    for name in ['StopFailure', 'errorOccurred']:
        receive(data,'error','--event',name)
    receive(dict(data,status='error'),'error','--event','AfterAgent')
    receive(dict(data,error={'code':1}),'error','--event','agentStop')
    receive(dict(data,error=None),'done','--event','Stop')
    # Official Stop payloads always include `error`; an empty value means success.
    receive(dict(data,error=''),'done','--event','Stop')
    # Antigravity subagents send their own conversationId plus a parent/root id in the
    # common hook payload. They must not appear as separate island sessions.
    receive(dict(data, conversationId='sub-1', parentConversationId='parent-1',
                 rootConversationId='parent-1', nestingDepth=1), 'tool_start',
            session_id='antigravity:parent-1')
    receive(dict(data, conversationId='sub-2', parentConversationId='parent-1',
                 agentName='research'), 'tool_start', session_id='antigravity:parent-1')
    receive(dict(data, conversationId='sub-3', rootConversationId='parent-1'), 'tool_start',
            session_id='antigravity:parent-1')
    receive(dict(data, conversationId='sub-4', parentConversationId='x'*481,
                 rootConversationId='parent-1'), 'tool_start', session_id='antigravity:parent-1')
    receive(dict(data, conversationId='sub-5', parentConversationId='parent-1',
                 agent='cursor'), 'tool_start', session_id='cursor:parent-1')
    # Deeply nested subagents fold to the root even when the direct parent is also present.
    receive(dict(data, conversationId='sub-8', parentConversationId='child-1',
                 rootConversationId='root-1', nestingDepth=2), 'tool_start',
            session_id='antigravity:root-1')
    receive(dict(data, conversationId='sub-9', parentConversationId='parent-1',
                 rootConversationId='x'*481, nestingDepth=2), 'tool_start',
            session_id='antigravity:parent-1')
    # A child's normal Stop/SessionEnd must not close or complete the parent turn.
    def receive_none(payload, *args):
        run(payload, *args)
        with server.accept()[0] as c:
            assert c.recv(1) == b''
    receive_none(dict(data, conversationId='child-stop', parentConversationId='parent-1',
                      error=''), '--event', 'Stop')
    receive_none(dict(data, conversationId='child-stop', parentConversationId='parent-1',
                      terminationReason='USER_CANCELED'), '--event', 'Stop')
    receive_none(dict(data, conversationId='child-stop', parentConversationId='parent-1'),
                 '--event', 'SessionEnd')
    # A child's error still rolls up to the parent.
    receive(dict(data, conversationId='child-stop', parentConversationId='parent-1',
                 terminationReason='ERROR'), 'error', '--event', 'Stop',
            session_id='antigravity:parent-1')
    # A child's title must not overwrite the parent card title.
    receive(dict(data, conversationId='child-title', parentConversationId='parent-1',
                 conversationTitle='子智能体标题'), 'tool_start', '--event', 'PreToolUse',
            session_id='antigravity:parent-1', title=None)
    # The same parent-field convention works for every native harness, not just agy.
    receive(dict(data, session_id='sub-6', parentSessionId='parent-2'),
            'tool_start', '--agent', 'codex', session_id='codex:parent-2')
    receive(dict(data, conversationId='sub-7', root_session_id='parent-3'),
            'tool_start', '--agent', 'claude', session_id='claude:parent-3')
    # A self-referential or explicitly non-subagent field must not erase a standalone card.
    receive(dict(data, conversationId='solo', parentSessionId='solo'),
            'tool_start', '--agent', 'codex', session_id='codex:solo')
    receive(dict(data, conversationId='root', parentSessionId='parent-x', nestingDepth=0),
            'tool_start', '--agent', 'codex', session_id='codex:root')
    receive(dict(data, conversationId='root2', parentSessionId='parent-x', origin='session'),
            'tool_start', '--agent', 'codex', session_id='codex:root2')
    receive(dict(data,agent='copilot',toolInput=json.dumps({'CommandLine':'npm test'})),'pending','--event','permissionRequest')
    receive(dict(data,toolArgs=json.dumps({'CommandLine':'npm test'})),'tool_start','--agent','copilot','--event','preToolUse')
    receive(dict(data,toolArgs={'CommandLine':'npm test'}),'tool_start','--agent','copilot','--event','preToolUse')
    receive(dict(data,cwd='/tmp',tool_result={'error':{'message':'SECRET'},'result_type':'failure'}),'tool_end','--agent','copilot','--event','postToolUse',summary='工具执行失败')
    # Copilot's native camelCase userPromptSubmitted starts a new round after a stop.
    cp = dict(session_id='cp-1', hook_event_name='userPromptSubmitted', prompt='SECRET prompt')
    receive(dict(cp, hook_event_name='agentStop'), 'done', '--agent', 'copilot', '--event', 'agentStop')
    receive(cp, 'working', '--agent', 'copilot', '--event', 'userPromptSubmitted', title=None, summary=None)
    receive(dict(cp, hook_event_name='agentStop'), 'done', '--agent', 'copilot', '--event', 'agentStop')
    # Free-text title/_title/summary and arbitrary tool_input.ToolName must not cross the native probes.
    for agent in ['antigravity', 'claude', 'codex', 'cursor', 'gemini', 'copilot']:
        receive(dict(data, toolCall=dict(name='run_command', id='x', args={'ToolName': 'SECRET_ToolName'})),
                'tool_start', '--agent', agent, '--event', 'PreToolUse',
                title=None, summary=None, tool='run_command', call_id='x')
        receive(dict(data, title='SECRET title', _title='SECRET _title', summary='SECRET summary',
                     toolCall=dict(name='run_command', id='x', args={})),
                'tool_start', '--agent', agent, '--event', 'PreToolUse',
                title=None, summary=None, tool='run_command', call_id='x')
        receive(dict(data, title='SECRET title', _title='SECRET _title', summary='SECRET summary',
                     toolCall=dict(name='read', id='p', args={'Path': '/tmp/a/note.txt'})),
                'tool_start', '--agent', agent, '--event', 'PreToolUse',
                title=None, summary='note.txt', tool='read', call_id='p')
    # Explicit Pi session name and fixed status copy remain, while arbitrary summary text is dropped.
    receive(dict(session_id='p1', cwd='/tmp/pi', title='任务甲', summary='SECRET summary'),
            'pending', '--agent', 'pi', '--event', 'pending', title='任务甲', summary=None)
    ide = 'com.google.antigravity-ide'
    receive(dict(data,host_app=ide),'tool_start',host_app=ide)
    for key in ['__CFBundleIdentifier','TERM_PROGRAM']: os.environ.pop(key,None)
    # Stop ancestor discovery at launchd, but retain a real session PID.
    isolated = dict(data,pid=os.getpid())
    for folder, host in [('antigravity-ide',ide),('antigravity','com.google.antigravity'),('antigravity-cli',None)]:
        receive(dict(isolated,transcriptPath='/tmp/'+folder+'/brain/x'),'tool_start','--parent','1',host_app=host)
    os.environ['__CFBundleIdentifier'] = 'com.apple.Terminal'
    receive(isolated,'tool_start','--parent','1',host_app='com.apple.Terminal')
    receive(dict(sessionId='cli',hook_event_name='Notification',notification_type='elicitation_dialog'),
            'pending','--agent','copilot','--event','notification')
    receive(dict(data,toolCall=dict(name='run_command',args={'CommandLine':'API_TOKEN=SECRET npm test'})), 'tool_start')
    for agent,name,kind in [('cursor','sessionStart','session_start'),('copilot','Notification','pending'),('codex','Stop','done'),('claude','PermissionRequest','pending'),('gemini','BeforeTool','tool_start'),('opencode','sessionEnd','session_end'),('pi','tool_end','tool_end')]:
        receive(dict(session_id='1',hook_event_name=name,notification_type='permission_prompt'),kind,'--agent',agent)
    # Real Codex hook payloads (snake_case fields, tool_input/tool_response/tool_use_id).
    cx = dict(session_id='cx-1', cwd='/tmp/codex-project', hook_event_name='SessionStart', source='startup')
    receive(cx, 'session_start', '--agent', 'codex', workspace='/tmp/codex-project')
    receive(dict(cx, hook_event_name='UserPromptSubmit', prompt='hi'), 'working', '--agent', 'codex')
    receive(dict(cx, hook_event_name='PreToolUse', tool_name='Bash', tool_input={'command': 'git status'}, tool_use_id='call_1'),
            'tool_start', '--agent', 'codex', tool='Bash', call_id='call_1', summary='git')
    receive(dict(cx, hook_event_name='PreToolUse', tool_name='Bash', tool_input={'cmd': 'git status'}, tool_use_id='call_cmd'),
            'tool_start', '--agent', 'codex', tool='Bash', call_id='call_cmd', summary='git')
    receive(dict(cx, hook_event_name='PreToolUse', tool_name='Bash', tool_input={'cmd': 'API_TOKEN=SECRET npm test'}, tool_use_id='call_cmd_secret'),
            'tool_start', '--agent', 'codex', tool='Bash', call_id='call_cmd_secret', summary=None)
    receive(dict(cx, hook_event_name='PostToolUse', tool_name='Bash', tool_input={'command': 'git status'}, tool_response='ok', tool_use_id='call_1'),
            'tool_end', '--agent', 'codex', tool='Bash', call_id='call_1')
    receive(dict(cx, hook_event_name='PostToolUse', tool_name='Bash', tool_input={'command': 'git status'}, tool_response={'error': 'SECRET'}, tool_use_id='call_1'),
            'tool_end', '--agent', 'codex', tool='Bash', call_id='call_1', summary='工具执行失败')
    receive(dict(cx, hook_event_name='PostToolUse', tool_name='Bash', tool_input={'command': 'git status'}, tool_response=json.dumps({'error': 'SECRET'}), tool_use_id='call_1'),
            'tool_end', '--agent', 'codex', tool='Bash', call_id='call_1', summary='工具执行失败')
    # Codex PermissionRequest fires before approval routing (auto-review vs human) and
    # carries no reviewer field, so it cannot prove a person must act. An isolated
    # auto-review sequence must never be reported as a user-approval wait.
    receive(dict(cx, hook_event_name='PermissionRequest', tool_name='Bash', tool_input={'command': 'echo hi', 'sandbox_permissions': 'require_escalated'}),
            'working', '--agent', 'codex', tool='Bash')
    # A recognizable no-approval permission mode is not a wait either.
    receive(dict(cx, hook_event_name='PermissionRequest', tool_name='Bash', tool_input={'command': 'echo hi'}, permission_mode='bypassPermissions'),
            'working', '--agent', 'codex', tool='Bash')
    # Auto-review resolves it and the tool runs: no pending residual.
    receive(dict(cx, hook_event_name='PostToolUse', tool_name='Bash', tool_use_id='call_auto', tool_response='ok'),
            'tool_end', '--agent', 'codex', tool='Bash', call_id='call_auto')
    # A blocking Codex questionnaire is a real user wait; the async form is not.
    receive(dict(cx, hook_event_name='PreToolUse', tool_name='request_user_input', tool_use_id='call_q',
                 tool_input={'questions': [{'header': 'H', 'question': 'Q'}]}),
            'pending', '--agent', 'codex', tool='request_user_input', call_id='call_q')
    receive(dict(cx, hook_event_name='PreToolUse', tool_name='request_user_input_async', tool_use_id='call_qa',
                 tool_input={'questions': [{'title': 'Q'}]}),
            'tool_start', '--agent', 'codex', tool='request_user_input_async')
    # Non-Codex permission signals are unchanged.
    receive(dict(session_id='claude-1', hook_event_name='PreToolUse', tool_name='AskUserQuestion', tool_input={'questions': []}),
            'pending', '--agent', 'claude', tool='AskUserQuestion')
    receive(dict(cx, hook_event_name='Stop', last_assistant_message='done'), 'done', '--agent', 'codex')
    receive(dict(cx, hook_event_name='Interrupt'), 'session_end', '--agent', 'codex')
    receive(dict(cx, hook_event_name='SessionEnd', reason='other'), 'session_end', '--agent', 'codex')
    # Pi extension payloads: passive tool/error/prompt mapping and bounded summary fields.
    receive(dict(session_id='p1',cwd='/tmp/pi',tool='bash',call_id='c1',tool_input={'command':'git status'}),
            'tool_start','--agent','pi','--event','tool_start',session_id='pi:p1',tool='bash',call_id='c1',summary='git')
    receive(dict(session_id='p1',cwd='/tmp/pi',tool='bash',call_id='c1',tool_input={'command':'API_TOKEN=SECRET npm test'}),
            'tool_start','--agent','pi','--event','tool_start',summary=None)
    receive(dict(session_id='p1',cwd='/tmp/pi',tool='read',call_id='c2',tool_input={'path':'/tmp/a/secret.txt'}),
            'tool_start','--agent','pi','--event','tool_start',summary='secret.txt')
    receive(dict(session_id='p1',cwd='/tmp/pi',tool='bash',call_id='c1',isError=True),
            'tool_end','--agent','pi','--event','tool_end',call_id='c1',summary='工具执行失败')
    receive(dict(session_id='p1',cwd='/tmp/pi',tool='bash',call_id='c1',isError=False),
            'tool_end','--agent','pi','--event','tool_end',summary=None)
    receive(dict(session_id='p1',cwd='/tmp/pi',summary='等待确认',title='任务甲'),
            'pending','--agent','pi','--event','pending',summary='等待确认',title='任务甲')
    # Explicit RPC background flag travels from Pi extension payload to the app event.
    receive(dict(session_id='p1',cwd='/tmp/pi',background=True,tool='bash',call_id='b1'),
            'tool_start','--agent','pi','--event','tool_start',session_id='pi:p1',background=True)
    receive(dict(session_id='p1',cwd='/tmp/pi',background=True),
            'done','--agent','pi','--event','done',session_id='pi:p1',background=True)
    # Absent/false background on ordinary Pi is an explicit interactive mode, and
    # background claims from other agents must not create a background card.
    receive(dict(session_id='p2',cwd='/tmp/pi',tool='bash',call_id='b2'),
            'tool_start','--agent','pi','--event','tool_start',session_id='pi:p2',background=False)
    receive(dict(session_id='p2',cwd='/tmp/pi',background=False),
            'done','--agent','pi','--event','done',session_id='pi:p2',background=False)
    receive(dict(data, conversationId='bg-other', background=True),
            'tool_start','--agent','claude',session_id='claude:bg-other',background=None)
    # Folded Pi child activity must not turn an interactive parent card background.
    receive(dict(session_id='child-bg',cwd='/tmp/pi',background=True,root_session_id='parent-9',tool='read',tool_input={'path':'/tmp/a/x'}),
            'tool_start','--agent','pi','--event','tool_start',session_id='pi:parent-9',background=None)
    receive_none(dict(session_id='p1',cwd='/tmp/pi',root_session_id='parent-9'),'--agent','pi','--event','done')
    # Plugin-based hosts: exercise the bundled hook scripts end to end with a temporary
    # probe link and isolated socket. Only synthetic, redacted payloads are used.
    import pathlib
    probe_link = pathlib.Path(os.environ['HOME']) / '.notch-island/bin/notch-island-hook'
    probe_link.parent.mkdir(parents=True, exist_ok=True)
    if not probe_link.exists():
        probe_link.symlink_to(os.path.abspath(sys.argv[1]))

    def run_script(script, payload, env_extra=None):
        env = os.environ.copy()
        if env_extra:
            env.update(env_extra)
        result = subprocess.run(['sh', script], input=json.dumps(payload).encode(), env=env,
                                capture_output=True, timeout=3, check=True)
        assert not result.stdout and not result.stderr, (result.stdout, result.stderr)

    def expect_script(script, payload, expected, env_extra=None, *args, **fields):
        run_script(script, payload, env_extra)
        with server.accept()[0] as c:
            line = c.makefile('rb').read()
            assert line.endswith(b'\n') and line.count(b'\n') == 1 and b'SECRET' not in line
            e = json.loads(line)
            assert e['event'] == expected and e['v'] == 1 and e['pid'] > 1, e
            for key, value in fields.items(): assert e.get(key) == value, (key, e)

    def expect_script_none(script, payload, env_extra=None):
        run_script(script, payload, env_extra)
        with server.accept()[0] as c:
            assert c.recv(1) == b''

    doubao_script = os.path.join(os.getcwd(), 'integrations/doubao-agent-island/com.doubao/hooks/agent-island.sh')
    db = dict(session_id='db-1', cwd='/tmp/doubao', hook_event_name='PreToolUse', tool_name='Bash',
              tool_use_id='d1', tool_input={'command': 'npm test'}, prompt='SECRET prompt',
              last_assistant_message='SECRET answer', runtime_type='local', model='seed')
    expect_script(doubao_script, db, 'tool_start', None, session_id='doubao:db-1', agent='doubao',
                  workspace='/tmp/doubao', tool='Bash', call_id='d1', summary='npm', title=None)
    expect_script(doubao_script, dict(db, tool_input={'command': 'API_TOKEN=SECRET npm test'}), 'tool_start',
                  None, session_id='doubao:db-1', tool='Bash', summary=None)
    expect_script(doubao_script, dict(session_id='db-1', cwd='/tmp/doubao', hook_event_name='UserPromptSubmit',
                                      prompt='SECRET prompt'), 'working', None, agent='doubao', title=None, summary=None)
    expect_script(doubao_script, dict(db, hook_event_name='PostToolUse', tool_response={'error': 'SECRET'}),
                  'tool_end', None, agent='doubao', tool='Bash', call_id='d1', summary='工具执行失败')
    expect_script(doubao_script, dict(db, hook_event_name='PostToolUse', tool_response={'ok': 'SECRET'}),
                  'tool_end', None, agent='doubao', summary='npm')
    expect_script(doubao_script, dict(session_id='db-1', cwd='/tmp/doubao', hook_event_name='Stop',
                                      last_assistant_message=None), 'done', None, agent='doubao', title=None, summary=None)
    # External plugin hosts report the host bundle ID when no app process ancestor is available.
    os.environ['__CFBundleIdentifier'] = 'com.work.pc.doubao'
    os.environ.pop('TERM_PROGRAM', None)
    receive(dict(session_id='db-host', cwd='/tmp/doubao', pid=os.getpid(), hook_event_name='Stop'), 'done',
            '--agent', 'doubao', '--event', 'Stop', '--parent', '1', host_app='com.work.pc.doubao')
    # Missing probe: the plugin hook stays silent and exits zero.
    missing_home = os.path.join(os.environ['HOME'], 'plugin-no-probe-home')
    os.makedirs(missing_home, exist_ok=True)
    run_script(doubao_script, db, {'HOME': missing_home})

    wb_plugin = os.path.join(os.getcwd(), 'integrations/workbuddy-agent-island/plugins/agent-island')
    wb_script = os.path.join(wb_plugin, 'hooks/agent-island.sh')
    wb_env = {'CODEBUDDY_PLUGIN_ROOT': wb_plugin}
    wb = dict(session_id='wb-1', cwd='/tmp/workbuddy', hook_event_name='PreToolUse', tool_name='Write',
              tool_use_id='w1', tool_input={'file_path': '/tmp/a/note.txt', 'content': 'SECRET'},
              prompt='SECRET prompt', tool_response={'content': 'SECRET'},
              transcript_path='/tmp/SECRET.jsonl', message='SECRET message', last_assistant_message='SECRET')
    expect_script(wb_script, wb, 'tool_start', wb_env, session_id='workbuddy:wb-1', agent='workbuddy',
                  workspace='/tmp/workbuddy', tool='Write', call_id='w1', summary='note.txt', title=None)
    for name, kind in [('SessionStart', 'session_start'), ('UserPromptSubmit', 'working'),
                       ('PostToolUse', 'tool_end'), ('Stop', 'done'), ('SessionEnd', 'session_end')]:
        expect_script(wb_script, dict(wb, hook_event_name=name), kind, wb_env, agent='workbuddy', title=None)
    expect_script(wb_script, dict(wb, hook_event_name='PostToolUseFailure'), 'tool_end', wb_env,
                  agent='workbuddy', summary='工具执行失败')
    expect_script(wb_script, dict(wb, hook_event_name='PermissionRequest'), 'pending', wb_env, agent='workbuddy')
    expect_script(wb_script, dict(wb, hook_event_name='Notification', notification_type='permission_prompt'),
                  'pending', wb_env, agent='workbuddy')
    expect_script(wb_script, dict(wb, hook_event_name='StopFailure'), 'error', wb_env, agent='workbuddy')
    expect_script(wb_script, dict(wb, hook_event_name='Stop', error={'message': 'SECRET'}), 'error', wb_env, agent='workbuddy')
    expect_script(wb_script, dict(wb, hook_event_name='PostToolUse', is_error=True), 'tool_end', wb_env,
                  agent='workbuddy', summary='工具执行失败')
    expect_script_none(wb_script, dict(wb, hook_event_name='Notification', notification_type='idle_prompt'), wb_env)
    run_script(wb_script, wb, {'HOME': missing_home, 'CODEBUDDY_PLUGIN_ROOT': wb_plugin})
    os.environ['__CFBundleIdentifier'] = 'com.tencent.workbuddy.mac'
    receive(dict(session_id='wb-host', cwd='/tmp/workbuddy', pid=os.getpid(), hook_event_name='Stop'), 'done',
            '--agent', 'workbuddy', '--event', 'Stop', '--parent', '1', host_app='com.tencent.workbuddy.mac')
    print('Doubao Work and WorkBuddy plugin hook scripts passed')
    show('connected', [receive(data,'tool_start') for _ in range(50)])
    payload = json.dumps(dict(data,hookEventName='PostToolUse',error='SECRET',toolCall=dict(name='write_file',args={'content':'SECRET'+'a'*65536}))).encode()
    with open_input() as proc:
        proc.stdin.write(payload[:100]); proc.stdin.flush()
        time.sleep(0.01)  # Fragment arrives after the old 4 ms deadline, within the 150 ms budget.
        proc.stdin.write(payload[100:]); proc.stdin.flush(); proc.stdin.close()
        lines = []
        # Start Stop after the fragment is complete. It receives a later start timestamp;
        # either connection may arrive first on loaded machines, so collect both events.
        stop_proc = subprocess.Popen([sys.argv[1], '--agent', 'antigravity', '--event', 'Stop'],
                                     stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        stop_proc.stdin.write(json.dumps(data).encode()); stop_proc.stdin.close()
        while len(lines) < 2:
            with server.accept()[0] as other:
                line = other.makefile('rb').read()
            if line:
                lines.append(line)
        stop_proc.wait(timeout=5)
        stop_out = stop_proc.stdout.read(); stop_err = stop_proc.stderr.read()
        assert stop_proc.returncode == 0 and stop_out == b'' and stop_err == b'', (stop_out, stop_err)
        assert proc.wait(timeout=2) == 0
        out = proc.stdout.read(); err = proc.stderr.read()
        assert out == b'' and err == b'', (out, err)
        events = []
        for line in lines:
            assert line.endswith(b'\n') and line.count(b'\n') == 1 and b'SECRET' not in line
            events.append((line, json.loads(line)))
        late = next(e for line, e in events if e['event'] == 'tool_end')
        stop = next(e for line, e in events if e['event'] == 'done')
        line = next(line for line, e in events if e['event'] == 'tool_end')
        assert late['tool'] == 'write_file' and late['ts'] < stop['ts']
    with open_input() as proc, server.accept()[0] as client:
        assert proc.wait(timeout=3) == 0 and client.recv(1) == b''
    run(dict(data,content='x'*1048576))
    with server.accept()[0] as client: assert client.recv(1) == b''
disconnected()  # stale socket: ECONNREFUSED instead of ENOENT
