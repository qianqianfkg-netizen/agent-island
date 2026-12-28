import Foundation
import Shared

func testStates() {
    let s = Store()
    for (event, status) in [(Event.Kind.session_start, Status.running), (.pending, .pending), (.tool_end, .running), (.error, .error), (.done, .done)] {
        s.apply(Event(agent: .dsh, id: "a", event: event))
        check(s.ordered.first?.status, status)
    }
    s.apply(Event(agent: .dsh, id: "a", event: .session_end))
    precondition(s.ordered[0].unread)
    s.apply(Event(agent: .codex, id: "a", event: .working))
    check(s.ordered.count, 2)
    s.apply(Event(agent: .codex, id: "a", event: .session_end))
    check(s.ordered.count, 1)
    s.archive(s.ordered[0].id)
    precondition(s.ordered.isEmpty)
}

func testElapsedTimer() {
    let store = Store()
    let t0 = Date(timeIntervalSince1970: 1_700_000_000)
    var ts: Int64 = 1
    func emit(_ id: String, _ kind: Event.Kind, at offset: TimeInterval) {
        var e = Event(agent: .dsh, id: id, event: kind)
        e.ts = ts; ts += 1
        store.apply(e, now: t0.addingTimeInterval(offset))
    }
    emit("live", .working, at: 0)
    emit("live", .pending, at: 2)
    check(store.sessions["dsh:live"]?.elapsedText, nil)
    emit("live", .done, at: 5)
    check(store.sessions["dsh:live"]?.elapsedText, "0:03")
    check(store.sessions["dsh:live"]?.since, t0.addingTimeInterval(5))
    emit("live", .done, at: 9)
    check(store.sessions["dsh:live"]?.elapsedText, "0:03")
    check(store.sessions["dsh:live"]?.updated, t0.addingTimeInterval(5))
    emit("live", .error, at: 12)
    check(store.sessions["dsh:live"]?.status, .error)
    check(store.sessions["dsh:live"]?.elapsedText, "0:03")
    emit("err", .working, at: 0)
    emit("err", .error, at: 7)
    check(store.sessions["dsh:err"]?.elapsedText, "0:07")
    emit("err", .error, at: 20)
    check(store.sessions["dsh:err"]?.elapsedText, "0:07")
    emit("live", .working, at: 20)
    check(store.sessions["dsh:live"]?.elapsedText, nil)
    check(store.sessions["dsh:live"]?.since, t0.addingTimeInterval(20))
    emit("live", .done, at: 24)
    check(store.sessions["dsh:live"]?.elapsedText, "0:04")
    emit("only", .done, at: 0)
    check(store.sessions["dsh:only"]?.elapsedText, "0:00")
    emit("long", .working, at: 0)
    emit("long", .done, at: 3661)
    check(store.sessions["dsh:long"]?.elapsedText, "1:01:01")
}

func testDSHLabels() {
    let store = Store()
    var a = Event(agent: .dsh, id: "a", event: .pending)
    a.workspace = "/tmp/Workspace"; a.title = "任务甲"; a.summary = "等待审批"; a.tool = "bash"
    var b = Event(agent: .dsh, id: "b", event: .working)
    b.workspace = a.workspace; b.title = "任务乙"; b.summary = "思考中"
    store.apply(a); store.apply(b)
    check(store.counts, [1,1,0])
    check(store.ordered.map(\.project), ["Workspace", "Workspace"])
    check(store.ordered.map(\.detail), ["等待审批 · 任务甲", "任务乙"])
    check(store.ordered.first?.activity, "bash · 等待审批")
    a.event = .working; a.title = nil; a.summary = "思考中"; a.tool = nil
    store.apply(a)
    check(store.counts, [2,0,0]); check(store.sessions[a.key]?.detail, "任务甲")
}

func testCleanup() {
    let store = Store()
    let start = Date()
    for (i, event) in [Event.Kind.done, .pending, .working, .error, .tool_start].enumerated() {
        var e = Event(agent: .dsh, id: String(i), event: event)
        e.pid = i == 2 ? 2147483647 : getpid()
        store.apply(e, now: start.addingTimeInterval(Double(i)))
    }
    check(store.counts, [2,2,1])
    check(store.ordered.map(\.status), [.pending, .error, .running, .running, .done])
    store.pruneDead()
    check(store.counts, [1,2,1])
    store.expire(now: start.addingTimeInterval(1900))
    check(store.counts, [0,1,1])
    for id in store.sessions.keys { store.archive(id) }
    check(store.counts, [0,0,0])
}

func testApprovalNoInference() {
    let s = Store()
    func emit(_ event: Event.Kind, _ tool: String = "run_command", _ call: String = "1") {
        var e = Event(agent: .antigravity, id: "a", event: event)
        e.tool = tool; e.call_id = call
        s.apply(e)
    }
    emit(.tool_start, "ask_question")
    check(s.ordered.first?.summary, "等待回答问题")
    emit(.tool_end)
    check(s.ordered.first?.status, .running)
    // Antigravity has no approval hook: a slow tool stays running; no timeout guess exists.
    for tool in ["run_command", "write_file", "call_mcp_tool"] {
        emit(.tool_start, tool, "slow")
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        check(s.ordered.first?.status, .running)
        check(s.ordered.first?.summary, nil)
        check(s.ordered.first?.tool, tool)
        emit(.tool_end, tool, "slow")
        check(s.ordered.first?.status, .running)
    }
    var p = Event(agent: .antigravity, id: "a", event: .pending)
    p.summary = "等待审批"
    s.apply(p)
    check(s.ordered.first?.status, .pending)
    check(s.ordered.first?.summary, "等待审批")
    s.apply(Event(agent: .antigravity, id: "a", event: .done))
    check(s.ordered.first?.status, .done)
}

func testCodexWaitRegression() {
    let s = Store()
    var t: Int64 = 1
    func emit(_ id: String, _ kind: Event.Kind, tool: String? = nil, call: String? = nil) {
        var e = Event(agent: .codex, id: id, event: kind)
        e.ts = t; t += 1; e.tool = tool; e.call_id = call
        s.apply(e)
    }
    var notices: [Status] = []
    s.changed = { if let s = $0 { notices.append(s.status) } }
    emit("a", .pending, tool: "request_user_input", call: "q1")
    check(s.sessions["codex:a"]?.status, .pending)
    check(notices.first, .pending)
    emit("a", .tool_end, tool: "request_user_input", call: "q1")
    check(s.sessions["codex:a"]?.status, .running)
    check(s.sessions["codex:a"]?.summary, nil)
    emit("b", .pending, tool: "request_user_input", call: "q2")
    check(s.sessions["codex:b"]?.status, .pending)
    emit("b", .done)
    check(s.sessions["codex:b"]?.status, .done)
    emit("c", .pending, tool: "request_user_input", call: "q3")
    check(s.sessions["codex:c"]?.status, .pending)
    emit("c", .session_end)
    check(s.sessions["codex:c"] == nil, true)
    var claude = Event(agent: .claude, id: "claude-wait", event: .pending)
    claude.ts = t; t += 1
    s.apply(claude)
    check(s.sessions[claude.key]?.status, .pending)
}

func testFocus() {
    let store = Store()
    var alerts = [Status]()
    store.changed = { if let s = $0 { alerts.append(s.status) } }
    var done = Event(agent: .dsh, id: "1", event: .done)
    done.ts = 1
    done.host_app = "Terminal"
    store.activate(["terminal"])
    store.apply(done)
    check(store.counts, [0,0,0]); check(alerts, [])
    store.activate([])
    var start = Event(agent: .dsh, id: "1", event: .working)
    start.ts = 1
    store.apply(start); store.apply(done); store.apply(done)
    check(alerts, [.done]); check(store.counts, [0,0,1])
    let clicked = store.ordered[0]
    let apps = ["com.deepseek.dsh", "com.apple.Terminal"]
    func match(_ host: String) -> String? {
        var s = clicked; s.host = host
        return s.destination(in: apps, aliases: { $0 == apps[1] ? ["terminal"] : [] }, bundleID: { $0 })
    }
    check(match("Terminal"), apps[1]); check(match("unknown"), apps[0])
    var next = Event(agent: .dsh, id: "1", event: .working)
    next.ts = 2
    store.apply(next); store.apply(done)
    store.archiveOpened(clicked)
    check(store.counts, [1,0,0])
    done.ts = 3
    store.apply(done); store.archiveOpened(clicked)
    var late = Event(agent: .dsh, id: "1", event: .tool_end)
    late.ts = done.ts
    store.apply(late)
    check(store.counts, [0,0,1])
    store.archiveOpened(store.ordered[0])
    store.apply(late)
    check(store.counts, [0,0,0])
    late.ts = 2
    store.apply(late)
    check(store.counts, [0,0,0])
    store.apply(done)
    store.activate(["terminal"])
    store.apply(done); store.apply(late)
    check(store.counts, [0,0,0])
    store.recover(Event(agent: .dsh, id: "1", event: .working), since: Date())
    check(store.counts, [0,0,0])
}

func testCopilotResubmit() {
    let store = Store()
    var t: Int64 = 1
    func emit(_ kind: Event.Kind) {
        var e = Event(agent: .copilot, id: "cp", event: kind)
        e.ts = t; t += 1
        store.apply(e)
    }
    emit(.done)
    check(store.counts, [0, 0, 1])
    emit(.working)
    check(store.sessions["copilot:cp"]?.status, .running)
    emit(.done)
    check(store.sessions["copilot:cp"]?.status, .done)
    check(store.counts, [0, 0, 1])
}

func testDuplicateTerminalAllAgents() {
    let now = Int64(Date().timeIntervalSince1970 * 1000)
    for agent in Agent.allCases {
        let store = Store()
        store.activate([])
        func event(_ id: String, _ kind: Event.Kind, ts: Int64) -> Event {
            var e = Event(agent: agent, id: id, event: kind)
            e.ts = ts; e.host_app = "TestHost"; e.workspace = "/tmp/all"
            return e
        }
        // A duplicate terminal after dismissal must not resurrect the card.
        store.activate(["testhost"])
        store.apply(event("gone", .done, ts: now))
        check(store.counts, [0,0,0])
        store.activate([])
        store.apply(event("gone", .done, ts: now + 1))
        precondition(store.counts == [0,0,0], "\(agent) duplicate done resurrected")
        // A duplicate terminal while displayed must not invalidate the clicked snapshot.
        store.apply(event("card", .working, ts: now + 2))
        store.apply(event("card", .done, ts: now + 3))
        let card = store.ordered[0]
        store.apply(event("card", .done, ts: now + 4))
        store.archiveOpened(card)
        precondition(store.counts == [0,0,0], "\(agent) duplicate done refreshed card")
        // A real new turn still shows up.
        store.apply(event("next", .working, ts: now + 10))
        store.apply(event("next", .done, ts: now + 11))
        precondition(store.counts == [0,0,1], "\(agent) new turn suppressed")
        store.archive("\(agent.rawValue):next")
        // Repeated error stays dismissed; a different terminal outcome and older replay behave.
        store.apply(event("err", .error, ts: now + 20))
        check(store.counts, [0,1,0])
        store.archive("\(agent.rawValue):err")
        store.apply(event("err", .error, ts: now + 21))
        check(store.counts, [0,0,0])
        store.apply(event("switch", .done, ts: now + 30))
        store.apply(event("switch", .error, ts: now + 31))
        check(store.ordered[0].status, .error)
        let stable = store.ordered[0]
        store.apply(event("switch", .done, ts: now + 30))
        check(store.ordered[0].status, .error)
        check(store.ordered[0].generation, stable.generation)
    }
}

func testBackgroundPi() {
    let store = Store()
    let t0 = Date()
    store.backgroundArchive = 5
    check(BackgroundArchive.options.map(\.value), [0, 5, 15, 30, 60, -1])
    check(BackgroundArchive.defaultValue, 5)
    func event(_ id: String, _ kind: Event.Kind, background: Bool? = true, ts: Int64 = 1) -> Event {
        var e = Event(agent: .pi, id: id, event: kind)
        e.background = background; e.ts = ts; e.host_app = "com.apple.Terminal"; e.workspace = "/tmp/pi"
        return e
    }
    store.activate(["com.apple.terminal"])
    store.apply(event("bg", .working, ts: 1), now: t0)
    store.apply(event("bg", .done, ts: 2), now: t0.addingTimeInterval(1))
    check(store.counts, [0, 0, 1])
    store.activate(["com.apple.terminal"])
    check(store.counts, [0, 0, 1])
    let done = store.sessions["pi:bg"]!
    check(done.background, true); check(done.backgroundBadge, "后台"); check(done.defaultSilent, true)
    check(done.autoArchiveAt, t0.addingTimeInterval(6))
    store.apply(event("bg", .done, ts: 3), now: t0.addingTimeInterval(4))
    check(store.sessions["pi:bg"]?.autoArchiveAt, t0.addingTimeInterval(6))
    store.expire(now: t0.addingTimeInterval(5.9)); check(store.counts, [0, 0, 1])
    store.apply(event("bg", .session_end, ts: 4), now: t0.addingTimeInterval(5.95))
    check(store.counts, [0, 0, 1])
    store.expire(now: t0.addingTimeInterval(6)); check(store.counts, [0, 0, 0])

    store.apply(event("turn", .working, ts: 10), now: t0)
    store.apply(event("turn", .done, ts: 11), now: t0.addingTimeInterval(1))
    store.apply(event("turn", .working, ts: 12), now: t0.addingTimeInterval(2))
    check(store.sessions["pi:turn"]?.autoArchiveAt, nil)
    store.expire(now: t0.addingTimeInterval(6)); check(store.sessions["pi:turn"]?.status, .running)
    store.apply(event("turn", .done, ts: 13), now: t0.addingTimeInterval(10))
    check(store.sessions["pi:turn"]?.autoArchiveAt, t0.addingTimeInterval(15))
    store.expire(now: t0.addingTimeInterval(14.9)); check(store.sessions["pi:turn"]?.status, .done)
    store.expire(now: t0.addingTimeInterval(15)); check(store.sessions["pi:turn"] == nil, true)

    store.apply(event("err", .working, ts: 20), now: t0)
    store.apply(event("err", .error, ts: 21), now: t0)
    check(store.sessions["pi:err"]?.autoArchiveAt, nil); check(store.sessions["pi:err"]?.defaultSilent, false)
    store.expire(now: t0.addingTimeInterval(3600)); check(store.sessions["pi:err"]?.status, .error)
    store.apply(event("wait", .pending, ts: 22), now: t0)
    check(store.sessions["pi:wait"]?.autoArchiveAt, nil)
    store.expire(now: t0.addingTimeInterval(60)); check(store.sessions["pi:wait"]?.status, .pending)
    store.apply(event("err", .session_end, ts: 23), now: t0.addingTimeInterval(3601))
    check(store.sessions["pi:err"]?.status, .error)
    store.archive("pi:err"); store.archive("pi:wait")
    check(store.counts, [0, 0, 0])

    store.backgroundArchive = 0
    store.apply(event("now", .working, ts: 30), now: t0)
    store.apply(event("now", .done, ts: 31), now: t0)
    check(store.sessions["pi:now"] == nil, true)
    store.backgroundArchive = -1
    store.apply(event("never", .working, ts: 40), now: t0)
    store.apply(event("never", .done, ts: 41), now: t0)
    check(store.sessions["pi:never"]?.autoArchiveAt, nil)
    store.expire(now: t0.addingTimeInterval(100000)); check(store.sessions["pi:never"]?.status, .done)
    store.archive("pi:never")

    store.backgroundArchive = 5
    store.apply(event("pref", .working, ts: 50), now: t0)
    store.apply(event("pref", .done, ts: 51), now: t0)
    store.backgroundArchive = 0
    check(store.sessions["pi:pref"] == nil, true)

    store.backgroundArchive = 5
    store.activate(["com.apple.terminal"])
    store.apply(event("plain", .done, background: false, ts: 60), now: t0)
    check(store.sessions["pi:plain"] == nil, true)
    store.apply(event("omitted", .done, background: nil, ts: 61), now: t0)
    check(store.sessions["pi:omitted"] == nil, true)
    var other = Event(agent: .claude, id: "c", event: .done)
    other.ts = 62; other.host_app = "com.apple.Terminal"; other.background = true
    store.apply(other, now: t0); check(store.sessions["claude:c"] == nil, true)
    store.activate([])
    var visiblePi = event("plain", .working, background: nil, ts: 63)
    store.apply(visiblePi, now: t0)
    visiblePi.event = .done; visiblePi.ts = 64
    store.apply(visiblePi, now: t0.addingTimeInterval(1))
    let row = store.sessions["pi:plain"]!
    check(row.background, false); check(row.backgroundBadge, nil)
    check(row.defaultSilent, false); check(row.autoArchiveAt, nil)
    store.expire(now: t0.addingTimeInterval(1000)); check(store.sessions["pi:plain"]?.status, .done)
    store.archive("pi:plain")

    // Same id switching RPC -> interactive clears background mode and countdown; folded child does not.
    store.backgroundArchive = 5
    store.activate(["com.apple.terminal"])
    store.apply(event("switch", .working, background: true, ts: 70), now: t0)
    store.apply(event("switch", .done, background: true, ts: 71), now: t0.addingTimeInterval(1))
    check(store.sessions["pi:switch"]?.autoArchiveAt, t0.addingTimeInterval(6))
    store.apply(event("switch", .working, background: nil, ts: 72), now: t0.addingTimeInterval(2))
    check(store.sessions["pi:switch"]?.background, true)
    store.apply(event("switch", .working, background: false, ts: 73), now: t0.addingTimeInterval(3))
    check(store.sessions["pi:switch"]?.background, false)
    check(store.sessions["pi:switch"]?.autoArchiveAt, nil)
    store.apply(event("switch", .done, background: false, ts: 74), now: t0.addingTimeInterval(4))
    check(store.sessions["pi:switch"] == nil, true)
    store.activate([])
    store.apply(event("switch2", .working, background: true, ts: 80), now: t0)
    store.apply(event("switch2", .done, background: true, ts: 81), now: t0.addingTimeInterval(1))
    check(store.sessions["pi:switch2"]?.autoArchiveAt, t0.addingTimeInterval(6))
    store.apply(event("switch2", .working, background: false, ts: 82), now: t0.addingTimeInterval(2))
    check(store.sessions["pi:switch2"]?.background, false)
    check(store.sessions["pi:switch2"]?.autoArchiveAt, nil)
    store.apply(event("switch2", .done, background: false, ts: 83), now: t0.addingTimeInterval(3))
    check(store.sessions["pi:switch2"]?.defaultSilent, false)
    store.expire(now: t0.addingTimeInterval(6)); check(store.sessions["pi:switch2"]?.status, .done)
    store.archive("pi:switch2")

    store.apply(event("parent", .working, background: false, ts: 90), now: t0)
    store.apply(event("parent", .tool_start, background: nil, ts: 91), now: t0.addingTimeInterval(1))
    check(store.sessions["pi:parent"]?.background, false)
    store.apply(event("parent", .done, background: false, ts: 92), now: t0.addingTimeInterval(2))
    check(store.sessions["pi:parent"]?.autoArchiveAt, nil)
    store.archive("pi:parent")

    store.activate([])
    store.apply(event("parentbg", .working, background: true, ts: 93), now: t0)
    store.apply(event("parentbg", .done, background: true, ts: 94), now: t0.addingTimeInterval(1))
    check(store.sessions["pi:parentbg"]?.autoArchiveAt, t0.addingTimeInterval(6))
    store.apply(event("parentbg", .tool_start, background: nil, ts: 95), now: t0.addingTimeInterval(2))
    check(store.sessions["pi:parentbg"]?.background, true)
    check(store.sessions["pi:parentbg"]?.autoArchiveAt, nil)
    store.apply(event("parentbg", .done, background: true, ts: 96), now: t0.addingTimeInterval(3))
    check(store.sessions["pi:parentbg"]?.autoArchiveAt, t0.addingTimeInterval(8))
    store.expire(now: t0.addingTimeInterval(6)); check(store.sessions["pi:parentbg"] != nil, true)
    store.expire(now: t0.addingTimeInterval(8)); check(store.sessions["pi:parentbg"] == nil, true)

    store.apply(event("exit", .working, background: true, ts: 100), now: t0)
    store.apply(event("exit", .done, background: true, ts: 101), now: t0.addingTimeInterval(1))
    store.apply(event("exit", .session_end, background: false, ts: 102), now: t0.addingTimeInterval(2))
    check(store.sessions["pi:exit"]?.background, false)
    check(store.sessions["pi:exit"]?.autoArchiveAt, nil)
    store.expire(now: t0.addingTimeInterval(6)); check(store.sessions["pi:exit"]?.status, .done)
    store.archive("pi:exit")
    store.apply(event("exit2", .working, background: true, ts: 110), now: t0)
    store.apply(event("exit2", .done, background: true, ts: 111), now: t0.addingTimeInterval(1))
    store.apply(event("exit2", .session_end, background: nil, ts: 112), now: t0.addingTimeInterval(2))
    check(store.sessions["pi:exit2"]?.autoArchiveAt, t0.addingTimeInterval(6))
    store.expire(now: t0.addingTimeInterval(6)); check(store.sessions["pi:exit2"] == nil, true)
}

func testBackgroundTimer() {
    let store = Store()
    check(store.backgroundArchive, 5)
    store.backgroundArchive = 0.15
    func event(_ kind: Event.Kind, ts: Int64) -> Event {
        var e = Event(agent: .pi, id: "timer", event: kind)
        e.background = true; e.ts = ts
        return e
    }
    func advance(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
    store.apply(event(.working, ts: 1))
    store.apply(event(.done, ts: 2))
    check(store.counts, [0, 0, 1])
    advance(0.05); check(store.counts, [0, 0, 1])
    advance(0.25); check(store.counts, [0, 0, 0])
    store.apply(event(.working, ts: 3))
    store.apply(event(.done, ts: 4))
    advance(0.05)
    store.apply(event(.working, ts: 5))
    advance(0.3)
    check(store.sessions["pi:timer"]?.status, .running)
    store.apply(event(.session_end, ts: 6))
    check(store.sessions["pi:timer"] == nil, true)
}

func testSocketPressure() {
    var pair = [Int32](repeating: -1, count: 2)
    check(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair), 0)
    let writer = pair[0], reader = pair[1]
    defer { close(writer); close(reader) }
    check(fcntl(writer, F_SETFL, O_NONBLOCK), 0)
    let chunk = [UInt8](repeating: 0, count: 4096)
    while write(writer, chunk, chunk.count) > 0 {}
    check(errno, EAGAIN)
    let start = DispatchTime.now().uptimeNanoseconds
    writeAll(writer, Data([1]))
    let elapsed = DispatchTime.now().uptimeNanoseconds - start
    precondition(elapsed >= 30_000_000 && elapsed < 500_000_000)
    let drained = DispatchSemaphore(value: 0)
    DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(5)) {
        var buf = [UInt8](repeating: 0, count: 4096)
        var last: UInt8 = 0
        while true {
            let n = read(reader, &buf, buf.count)
            if n <= 0 { break }
            last = buf[n-1]
        }
        check(last, 2); drained.signal()
    }
    writeAll(writer, Data([2]))
    check(shutdown(writer, SHUT_WR), 0)
    check(drained.wait(timeout: .now() + 1), .success)
}
