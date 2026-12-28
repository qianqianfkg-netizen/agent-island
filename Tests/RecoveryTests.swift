import Foundation
import SQLite3
import Shared

func testRecoveryEligibilityAndSnapshot() throws {
    requireTempHome()
    let fm = FileManager.default
    let reg = Registry(root: home, resources: URL(fileURLWithPath: fm.currentDirectoryPath))
    let suite = "island-recovery-\(UUID().uuidString)"
    let prefs = UserDefaults(suiteName: suite)!
    defer { prefs.removePersistentDomain(forName: suite) }
    try reg.change(.claude, remove: false)
    check(Recovery.eligibleAgents(registry: reg, prefs: prefs), [.claude])
    prefs.set(true, forKey: "ignored.claude")
    check(Recovery.eligibleAgents(registry: reg, prefs: prefs).isEmpty, true)
    prefs.removeObject(forKey: "ignored.claude")
    try reg.change(.codex, remove: false)
    check(Recovery.eligibleAgents(registry: reg, prefs: prefs), [.claude, .codex])
    try reg.change(.claude, remove: true)
    check(Recovery.eligibleAgents(registry: reg, prefs: prefs), [.codex])
    try reg.change(.codex, remove: true)
    check(Recovery.eligibleAgents(registry: reg, prefs: prefs).isEmpty, true)

    var stale = Event(agent: .claude, id: "stale", event: .working)
    stale.host_app = "Terminal"; stale.pid = getpid()
    check(Recovery.shouldRecover(stale, enabled: [.claude], hosts: [:]), true)
    check(Recovery.shouldRecover(stale, enabled: [], hosts: [:]), false)
    var agy = Event(agent: .antigravity, id: "agy", event: .working)
    agy.host_app = "com.google.antigravity"; agy.pid = getpid()
    check(Recovery.shouldRecover(agy, enabled: [.antigravity], hosts: ["com.google.antigravity": getpid()]), true)
    check(Recovery.shouldRecover(agy, enabled: [.antigravity], hosts: ["com.google.antigravity": getpid() + 1]), false)
    check(Recovery.shouldRecover(agy, enabled: [], hosts: ["com.google.antigravity": getpid()]), false)

    let root = home + "/recovery-main"
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyy/MM/dd"
    let codexDir = root + "/.codex/sessions/\(formatter.string(from: Date()))/"
    try fm.createDirectory(atPath: codexDir, withIntermediateDirectories: true)
    let decoy = Process()
    decoy.executableURL = URL(fileURLWithPath: "/bin/sleep")
    decoy.arguments = ["60"]
    decoy.currentDirectoryURL = URL(fileURLWithPath: root)
    try decoy.run()
    defer { decoy.terminate() }
    usleep(100_000)
    let activeCodex = UUID().uuidString
    try writeFile(URL(fileURLWithPath: codexDir + "rollout-active-\(activeCodex).jsonl"),
                  Data("{\"type\":\"session_meta\",\"payload\":{\"cwd\":\"\(root)\"}}\n{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}\n".utf8))
    try writeFile(URL(fileURLWithPath: codexDir + "rollout-done-\(UUID()).jsonl"),
                  Data("{\"type\":\"session_meta\",\"payload\":{\"cwd\":\"\(root)\"}}\n{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}\n{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\"}}\n".utf8))
    let claude = root + "/.claude/sessions/", brain = root + "/.gemini/antigravity/brain/"
    let transcript = "/.system_generated/logs/transcript.jsonl"
    let active = Data("{\"type\":\"USER_INPUT\"}\n".utf8)
    for i in 0..<260 {
        let file = claude + "old-\(i).json", dir = brain + "old-\(i)"
        try writeFile(URL(fileURLWithPath: file), Data("{}".utf8))
        try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for path in [file, dir] {
            try fm.setAttributes([.modificationDate: Date().addingTimeInterval(i < 130 ? -3600 : -600)], ofItemAtPath: path)
        }
    }
    try writeFile(URL(fileURLWithPath: claude + "z.json"), Data("{\"sessionId\":\"test\",\"pid\":\(getpid()),\"status\":\"busy\"}".utf8))
    try writeFile(URL(fileURLWithPath: brain + "z" + transcript), active)
    try writeFile(URL(fileURLWithPath: root + "/.gemini/antigravity-ide/brain/ide" + transcript), active)
    try writeFile(URL(fileURLWithPath: brain + "sub" + transcript), active)
    let summaryPath = root + "/.gemini/antigravity/conversation_summaries.db"
    var summaries: OpaquePointer?
    check(sqlite3_open(summaryPath, &summaries), SQLITE_OK)
    check(sqlite3_exec(summaries, """
        CREATE TABLE conversation_summaries (conversation_id TEXT PRIMARY KEY, parent_conversation_id TEXT NOT NULL DEFAULT '', nesting_depth INTEGER NOT NULL DEFAULT 0);
        INSERT INTO conversation_summaries (conversation_id, parent_conversation_id, nesting_depth) VALUES ('sub', 'z', 1);
        """, nil, nil, nil), SQLITE_OK)
    check(sqlite3_close(summaries), SQLITE_OK)
    let desktop = "com.google.antigravity", ide = "com.google.antigravity-ide"
    let allAgents: Set<Agent> = [.claude, .codex, .antigravity]
    func snapshot(_ hosts: [String: Int32], agents: Set<Agent> = allAgents) -> [Event] {
        Recovery.snapshot(root: root, timeout: 1800, hosts: hosts, agents: agents).map { $0.0 }
    }
    check(snapshot([:], agents: [.codex]).count, 0)
    let running = try launchFakeCodex(root: root)
    defer { running.terminate() }
    let waitEnd = Date().addingTimeInterval(5)
    while Date() < waitEnd, runningPID(in: root, executableNames: ["codex"]) == nil { usleep(50_000) }
    check(runningPID(in: root, executableNames: ["codex"]), running.processIdentifier)
    try fm.setAttributes([.modificationDate: Date()], ofItemAtPath: codexDir + "rollout-active-\(activeCodex).jsonl")
    let recoveredAgents = Set(snapshot([:]).map(\.agent))
    check(recoveredAgents.contains(.codex), true)
    let codexCard = snapshot([:]).first { $0.agent == .codex }
    precondition(codexCard != nil)
    check(codexCard!.session_id, activeCodex)
    check(codexCard!.pid, running.processIdentifier)
    check(codexCard!.workspace, root)
    check(snapshot([desktop: getpid()], agents: []).count, 0)
    check(snapshot([desktop: getpid()], agents: [.claude]).map(\.agent), [.claude])
    check(snapshot([desktop: getpid()], agents: [.codex]).map(\.agent), [.codex])
    check(snapshot([desktop: getpid()], agents: [.antigravity]).count, 1)
    check(snapshot([desktop: Int32.max]).count, 2)
    for (host, id) in [(desktop, "z"), (ide, "ide")] {
        let events = snapshot([host: getpid()])
        let recoveredList = events.filter { $0.agent == .antigravity && $0.session_id != "sub" }
        check(recoveredList.count, 1)
        let recovered = recoveredList[0]
        check(recovered.session_id, id); check(recovered.host_app, host); check(recovered.pid, getpid())
        precondition(!events.contains { $0.agent == .antigravity && $0.session_id == "sub" })
    }
    func agyRoot(_ name: String, _ lines: [String]) throws -> [Event] {
        let agyRoot = home + "/" + name
        let path = agyRoot + "/.gemini/antigravity/brain/agy" + transcript
        try writeFile(URL(fileURLWithPath: path), Data((lines.joined(separator: "\n") + "\n").utf8))
        return Recovery.snapshot(root: agyRoot, timeout: 1800, hosts: [desktop: getpid()], agents: [.antigravity]).map { $0.0 }
            .filter { $0.agent == .antigravity && $0.session_id == "agy" }
    }
    check(try agyRoot("recovery-done", [
        "{\"type\":\"USER_INPUT\"}",
        "{\"type\":\"PLANNER_RESPONSE\",\"status\":\"DONE\"}"
    ]).count, 0)
    check(try agyRoot("recovery-done-empty", [
        "{\"type\":\"USER_INPUT\"}",
        "{\"type\":\"PLANNER_RESPONSE\",\"status\":\"DONE\",\"tool_calls\":[]}"
    ]).count, 0)
    let toolRound = try agyRoot("recovery-tools", [
        "{\"type\":\"USER_INPUT\"}",
        "{\"type\":\"PLANNER_RESPONSE\",\"status\":\"DONE\",\"tool_calls\":[{\"name\":\"run_command\"}]}",
        "{\"type\":\"GENERIC\"}"
    ])
    check(toolRound.count, 1); check(toolRound[0].event, .working)
    let streaming = try agyRoot("recovery-streaming", [
        "{\"type\":\"PLANNER_RESPONSE\",\"status\":\"RUNNING\"}"
    ])
    check(streaming.count, 1); check(streaming[0].event, .working)
}

func testRecoveryCancellation() throws {
    requireTempHome()
    let fm = FileManager.default
    let root = home + "/recovery-cancel"
    let claude = root + "/.claude/sessions/"
    try fm.createDirectory(atPath: claude, withIntermediateDirectories: true)
    for name in ["a", "b", "c"] {
        try writeFile(URL(fileURLWithPath: claude + name + ".json"),
                      Data("{\"sessionId\":\"\(name)\",\"pid\":\(getpid()),\"status\":\"busy\"}".utf8))
    }
    var calls = 0
    let stopped = Recovery.snapshot(root: root, timeout: 1800, hosts: [:], agents: [.claude], isCancelled: {
        calls += 1
        return true
    })
    check(stopped.count, 0)
    check(calls > 0, true)
    // Cancel after one iteration: the scan stops promptly instead of reading remaining history.
    var checks = 0
    let partial = Recovery.snapshot(root: root, timeout: 1800, hosts: [:], agents: [.claude], isCancelled: {
        checks += 1
        return checks > 1
    })
    precondition(partial.count <= 1 && checks == 2, "cancellation did not stop promptly: \(partial.count), \(checks)")
}

func testCodexProcessStartTime() throws {
    requireTempHome()
    let fm = FileManager.default
    let root = home + "/codex-start"
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyy/MM/dd"
    let dir = root + "/.codex/sessions/" + formatter.string(from: Date()) + "/"
    try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let id = UUID().uuidString
    let rollout = dir + "rollout-active-\(id).jsonl"
    try writeFile(URL(fileURLWithPath: rollout),
                  Data("{\"type\":\"session_meta\",\"payload\":{\"id\":\"\(id)\",\"cwd\":\"\(root)\"}}\n{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}\n".utf8))
    try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-0.5)], ofItemAtPath: rollout)
    let running = try launchFakeCodex(root: root)
    defer { running.terminate() }
    let waitEnd = Date().addingTimeInterval(5)
    while Date() < waitEnd, runningPID(in: root, executableNames: ["codex"]) == nil { usleep(50_000) }
    check(runningPID(in: root, executableNames: ["codex"]), running.processIdentifier)
    // A newly started Codex process in the same directory must not adopt an older rollout.
    check(Recovery.snapshot(root: root, timeout: 1800, hosts: [:], agents: [.codex]).isEmpty, true)
    // Once the rollout is actually updated after the process started, recovery is allowed again.
    try fm.setAttributes([.modificationDate: Date()], ofItemAtPath: rollout)
    let events = Recovery.snapshot(root: root, timeout: 1800, hosts: [:], agents: [.codex]).map { $0.0 }
    check(events.count, 1)
    check(events[0].session_id, id)
    check(events[0].pid, running.processIdentifier)
}
