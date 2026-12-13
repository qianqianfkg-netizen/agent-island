import json, os, socket, subprocess, sys, time

path = os.environ['NOTCH_ISLAND_SOCKET']
assert path.startswith('/tmp/')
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
with socket.socket(socket.AF_UNIX) as server:
    server.bind(path); server.listen(); server.settimeout(1)
    def receive(payload, expected, *args):
        duration = run(payload, *args)
        with server.accept()[0] as c:
            line = c.makefile('rb').read()
            assert line.endswith(b'\n') and line.count(b'\n') == 1 and b'SECRET' not in line
            e = json.loads(line)
            assert e['event'] == expected and e['v'] == 1 and e['pid'] > 1, e
            if e['agent']=='antigravity': assert e['session_id']=='antigravity:abc' and e['workspace']=='/tmp/a'
        return duration
    for name, kind in [('SessionStart','session_start'),('PreInvocation','working'),('PreToolUse','tool_start'),('PostToolUse','tool_end'),('PostInvocation','working'),('Stop','done')]:
        receive(data,kind,'--agent','antigravity','--event',name)
    receive(dict(data,terminationReason='ERROR'), 'error','--event','Stop')
    receive(dict(data,error='API_TOKEN=SECRET'), 'error','--event','Stop')
    receive(dict(data,toolCall=dict(name='run_command',args={'CommandLine':'API_TOKEN=SECRET npm test'})), 'tool_start')
    for agent,name,kind in [('cursor','sessionStart','session_start'),('copilot','Notification','pending'),('codex','Stop','done'),('claude','PermissionRequest','pending'),('gemini','BeforeTool','tool_start'),('opencode','sessionEnd','session_end')]:
        receive(dict(session_id='1',hook_event_name=name,notification_type='permission_prompt'),kind,'--agent',agent)
    show('connected', [receive(data,'tool_start') for _ in range(50)])
