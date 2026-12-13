import Foundation
import Shared

func check<T: Equatable>(_ a: T, _ b: T, line: Int = #line) {
    precondition(a == b, "line \(line): \(a) != \(b)")
}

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
testStates()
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
testCleanup()
func testApproval() {
    let s = Store()
    s.approvalDelay = 0.01
    func emit(_ event: Event.Kind, _ tool: String = "run_command", _ call: String = "1") {
        var e = Event(agent: .antigravity, id: "a", event: event)
        e.tool = tool; e.call_id = call
        s.apply(e)
    }
    func advance() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    emit(.tool_start, "ask_question")
    check(s.ordered.first?.summary, "等待回答问题")
    emit(.tool_end)
    check(s.ordered.first?.status, .running)
    emit(.tool_start); emit(.tool_end, "read_file", "2"); advance()
    check(s.ordered.first?.summary, "疑似等待审批：run_command")
    emit(.working); check(s.ordered.first?.status, .running)
    for end in [Event.Kind.tool_end, .working, .done] {
        emit(.tool_start); emit(end); advance()
        check(s.ordered.first?.status, end == .done ? .done : .running)
    }
    emit(.tool_start); s.archive("antigravity:a"); advance()
    precondition(s.sessions.isEmpty)
}
testApproval()
func testFocus() {
    let store = Store()
    var alerts = [Status]()
    store.changed = { if let s = $0 { alerts.append(s.status) } }
    var done = Event(agent: .dsh, id: "1", event: .done)
    done.host_app = "Terminal"
    store.activate(["terminal"])
    store.apply(done)
    check(store.counts, [0,0,0]); check(alerts, [])
    store.activate([])
    store.apply(done); store.apply(done)
    check(alerts, [.done]); check(store.counts, [0,0,1])
    store.activate(["terminal"])
    check(store.counts, [0,0,0])
    store.recover(Event(agent: .dsh, id: "1", event: .working), since: Date())
    check(store.counts, [0,0,0])
}
testFocus()

func testSetup() throws {
    precondition(home.hasPrefix("/tmp/island-check."))
    let reg = Registry(root: home, resources: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
    let fm = FileManager.default
    func write(_ file: URL, _ data: Data) throws {
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file)
    }
    for agent in Agent.allCases {
        let file = reg.config(agent)
        check(reg.connected(agent), false)
        precondition(!fm.fileExists(atPath: file.path))
        let original = Data("{\"other\":1,\"hooks\":{\"Stop\":[{\"command\":\"keep\"}]}}\n".utf8)
        if agent != .opencode { try write(file, original) }
        if agent == .dsh {
            _ = try reg.prepareDSH()
            check(try Data(contentsOf: file), original)
            check(try Data(contentsOf: URL(fileURLWithPath: file.path + ".bak-agent-island")), original)
            continue
        }
        try reg.change(agent, remove: false)
        let first = try Data(contentsOf: file)
        try reg.change(agent, remove: false)
        check(try Data(contentsOf: file), first)
        precondition(reg.connected(agent), agent.rawValue)
        if agent != .opencode {
            check(try Data(contentsOf: URL(fileURLWithPath: file.path + ".bak-agent-island")), original)
            precondition(String(decoding: first, as: UTF8.self).contains("keep"))
        }
        if agent == .claude {
            var obj = try JSONSerialization.jsonObject(with: first) as! Registry.JSON
            var hooks = obj["hooks"] as! [String: [Registry.JSON]]
            var group = hooks["SessionStart"]![0]
            var items = group["hooks"] as! [Registry.JSON]
            items[0]["timeout"] = 7
            items.append(["command":"keep-this-too"])
            group["hooks"] = items; hooks["SessionStart"] = [group]; obj["hooks"] = hooks
            try JSONSerialization.data(withJSONObject: obj).write(to: file)
        }
        if agent == .antigravity {
            var obj = try JSONSerialization.jsonObject(with: first) as! Registry.JSON
            let group = obj["agent-island"] as! Registry.JSON
            check(group.count, 6)
            obj["later"] = true
            try JSONSerialization.data(withJSONObject: obj).write(to: file)
        }
        try reg.change(agent, remove: true)
        check(reg.connected(agent), false)
        if agent == .opencode { precondition(!fm.fileExists(atPath: file.path)) }
        else if agent == .claude {
            let json = String(decoding: try Data(contentsOf: file), as: UTF8.self)
            precondition(json.contains("keep-this-too") && !json.contains("notch-island-hook"))
        }
        else if agent == .antigravity {
            let result = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! Registry.JSON
            check(result["later"] as? Bool, true); precondition(result["agent-island"] == nil)
        } else { check(try Data(contentsOf: file), original) }
    }
    let bad = Data("broken".utf8)
    try write(reg.config(.codex), bad)
    do { try reg.change(.codex, remove: false); fatalError("invalid JSON accepted") } catch {}
    check(try Data(contentsOf: reg.config(.codex)), bad)
    let formatter = DateFormatter(); formatter.dateFormat = "yyyy/MM/dd"
    let today = formatter.string(from: Date())
    try write(URL(fileURLWithPath: home + "/.codex/sessions/\(today)/rollout-\(UUID()).jsonl"), Data("{\"payload\":{\"type\":\"task_started\"}}\n".utf8))
    try write(URL(fileURLWithPath: home + "/.claude/sessions/one.json"), Data("{\"sessionId\":\"test\",\"pid\":\(getpid()),\"status\":\"busy\"}".utf8))
    try write(URL(fileURLWithPath: home + "/.gemini/antigravity/brain/one/.system_generated/logs/transcript.jsonl"), Data("{\"type\":\"USER_INPUT\"}\n".utf8))
    check(Set(Recovery.snapshot(root: home, timeout: 1800).map { $0.0.agent }), [.claude, .codex, .antigravity])
}
try testSetup()
print("Store tests passed")
