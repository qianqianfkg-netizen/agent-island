"""Optional macOS smoke test; run with a debug executable in an unlocked desktop session."""
import json, os, signal, socket, subprocess, sys, tempfile, time

with tempfile.TemporaryDirectory(dir='/tmp') as home:
    path = home + '/island.sock'
    app = subprocess.Popen([sys.argv[1]], env=dict(os.environ, HOME=home, NOTCH_ISLAND_SOCKET=path, ISLAND_TEST='1'), stdout=subprocess.PIPE, text=True)
    try:
        def sample():
            print(subprocess.check_output(['ps','-o','%cpu,rss,time','-p',str(app.pid)], text=True))
        def send(agent, event, pid=None):
            data = dict(v=1, agent=agent, session_id='test', event=event, host_app='test.terminal', workspace='/tmp/agent-island', pid=pid, summary={'pending':'等待回答问题','working':'整理测试结果','done':'构建成功'}.get(event))
            with socket.socket(socket.AF_UNIX) as s:
                s.connect(path)
                s.sendall(json.dumps(data).encode() + b'\n')
        def snap(hover, expected, name):
            app.send_signal(signal.SIGUSR1 if hover else signal.SIGUSR2)
            line = app.stdout.readline()
            print(line)
            assert expected in line
            if name and len(sys.argv)>2:
                time.sleep(.15)
                import shutil
                shutil.copyfile(home+'/snapshot.png', sys.argv[2]+'/'+name+'.png')
        time.sleep(2)
        sample()
        send('dsh','working'); send('codex','working',2147483647)
        time.sleep(.6)
        snap(False,'true [2, 0, 0]','compact')
        snap(True,'true [1, 0, 0]',None)
        # Expanded preview with several distinct agents visible at once.
        send('dsh','working',2147483647); send('codex','working',2147483647)
        send('antigravity','pending',2147483647); send('claude','done',2147483647)
        send('gemini','working',2147483647); send('cursor','done',2147483647)
        send('copilot','working',2147483647); send('opencode','done',2147483647); send('pi','working',2147483647)
        time.sleep(.4)
        snap(False,'true [5, 1, 3]','detail')
        for agent in ['dsh','codex','antigravity','claude','gemini','cursor','copilot','opencode','pi']:
            send(agent,'session_end')
        time.sleep(.3)
        app.send_signal(signal.SIGHUP)
        assert 'false [0, 0, 0]' in app.stdout.readline()
        send('claude','done')
        snap(False,'false [0, 0, 0]',None)
        time.sleep(3)
        sample()
    finally:
        app.terminate(); app.wait(timeout=3)
