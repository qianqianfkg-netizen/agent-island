import Foundation
import CryptoKit
import SQLite3
import Shared

func check<T: Equatable>(_ a: T, _ b: T, line: Int = #line) {
    precondition(a == b, "line \(line): \(a) != \(b)")
}

func requireTempHome(line: Int = #line) {
    let raw = ProcessInfo.processInfo.environment["TMPDIR"] ?? "/tmp"
    let base = URL(fileURLWithPath: raw).standardizedFileURL.path
    let resolved = URL(fileURLWithPath: home).standardizedFileURL.path
    precondition(resolved.hasPrefix(base + "/island-check.") || resolved.hasPrefix("/tmp/island-check."), "line \(line): not a temporary HOME")
}

func launchFakeCodex(root: String) throws -> Process {
    let fm = FileManager.default
    let dir = root + "/bin"
    try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let path = dir + "/codex"
    if !fm.fileExists(atPath: path) {
        try fm.copyItem(atPath: "/bin/sleep", toPath: path)
        chmod(path, 0o755)
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = ["60"]
    process.currentDirectoryURL = URL(fileURLWithPath: root)
    try process.run()
    return process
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

func testElapsedTimer() {
    let store = Store()
    let t0 = Date(timeIntervalSince1970: 1_700_000_000)
    var ts: Int64 = 1
    func emit(_ id: String, _ kind: Event.Kind, at offset: TimeInterval) {
        var e = Event(agent: .dsh, id: id, event: kind)
        e.ts = ts; ts += 1
        store.apply(e, now: t0.addingTimeInterval(offset))
    }
    // Running and waiting keep the live timer path (no frozen elapsed).
    emit("live", .working, at: 0)
    emit("live", .pending, at: 2)
    check(store.sessions["dsh:live"]?.elapsedText, nil)
    // Completion freezes the elapsed time measured from the current since (pending reset it at 2).
    emit("live", .done, at: 5)
    check(store.sessions["dsh:live"]?.elapsedText, "0:03")
    check(store.sessions["dsh:live"]?.since, t0.addingTimeInterval(5))
    // Duplicate terminal events do not advance or refresh the frozen elapsed time.
    emit("live", .done, at: 9)
    check(store.sessions["dsh:live"]?.elapsedText, "0:03")
    check(store.sessions["dsh:live"]?.updated, t0.addingTimeInterval(5))
    // A different terminal outcome keeps the already-completed elapsed time.
    emit("live", .error, at: 12)
    check(store.sessions["dsh:live"]?.status, .error)
    check(store.sessions["dsh:live"]?.elapsedText, "0:03")
    // Error terminal state also freezes; duplicate error does not advance it.
    emit("err", .working, at: 0)
    emit("err", .error, at: 7)
    check(store.sessions["dsh:err"]?.elapsedText, "0:07")
    emit("err", .error, at: 20)
    check(store.sessions["dsh:err"]?.elapsedText, "0:07")
    // A new turn in the same session restarts timing from scratch.
    emit("live", .working, at: 20)
    check(store.sessions["dsh:live"]?.elapsedText, nil)
    check(store.sessions["dsh:live"]?.since, t0.addingTimeInterval(20))
    emit("live", .done, at: 24)
    check(store.sessions["dsh:live"]?.elapsedText, "0:04")
    // A lone terminal event without prior activity freezes at zero.
    emit("only", .done, at: 0)
    check(store.sessions["dsh:only"]?.elapsedText, "0:00")
    // Long turns use h:mm:ss like the live timer.
    emit("long", .working, at: 0)
    emit("long", .done, at: 3661)
    check(store.sessions["dsh:long"]?.elapsedText, "1:01:01")
}
testElapsedTimer()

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
testDSHLabels()

@MainActor func testLogos() {
    for agent in Agent.allCases {
        let image = agentLogo(agent.rawValue)
        precondition(image?.isValid == true && image?.isTemplate == (agent != .pi), agent.rawValue)
    }
}
MainActor.assumeIsolated { testLogos() }

func testAntigravityInfo() throws {
    requireTempHome()
    let folder = home + "/.gemini/antigravity"
    let path = folder + "/conversation_summaries.db"
    let store = Store()
    var event = Event(agent: .antigravity, id: "antigravity:one", event: .working)
    event.workspace = "file:///tmp/Hook%20Project"
    store.apply(event)
    let row = store.ordered[0]
    check(row.project, "Hook Project")
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    check(AntigravityInfo.lookup(row, root: home), nil)
    precondition(!FileManager.default.fileExists(atPath: path))
    var db: OpaquePointer?
    check(sqlite3_open(path, &db), SQLITE_OK)
    let sql = """
    PRAGMA journal_mode=WAL;
    CREATE TABLE conversation_summaries (conversation_id TEXT PRIMARY KEY, workspace_uris TEXT, title TEXT);
    INSERT INTO conversation_summaries VALUES ('one', '["file:///tmp/My%20Project/"]', '  修复悬停  '),
      ('two', 'broken', '其他会话'), ('empty', '[]', '  ');
    """
    check(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
    let info = AntigravityInfo.lookup(row, root: home)!
    check(info.project, "My Project"); check(info.title, "修复悬停")
    store.updateInfo(info, for: row)
    check(store.ordered[0].project, "My Project"); check(store.ordered[0].detail, "修复悬停")
    check(store.ordered[0].since, row.since)
    var ide = row; ide.host = "com.google.antigravity-ide"
    check(AntigravityInfo.lookup(ide, root: home), nil)
    event.event = .tool_start; event.tool = "ask_question"
    store.apply(event, now: row.updated.addingTimeInterval(1))
    store.updateInfo(AntigravityInfo(project: nil, title: "过期"), for: row)
    check(store.ordered[0].chatTitle, "修复悬停"); check(store.ordered[0].detail, "等待回答问题")
    event.host_app = ide.host; event.workspace = "/tmp/ide"
    store.apply(event, now: row.updated.addingTimeInterval(2))
    check(store.ordered[0].project, "ide"); check(store.ordered[0].chatTitle, nil)
    store.archive(row.id); store.updateInfo(info, for: row); check(store.ordered.count, 0)
    func lookup(_ id: String) -> AntigravityInfo? {
        store.apply(Event(agent: .antigravity, id: id, event: .working))
        return AntigravityInfo.lookup(store.sessions["antigravity:" + id]!, root: home)
    }
    check(lookup("two"), AntigravityInfo(project: nil, title: "其他会话"))
    check(lookup("empty"), AntigravityInfo(project: nil, title: nil))
    check(lookup("' OR 1=1 --"), nil)
    check(sqlite3_close(db), SQLITE_OK)
    // macOS may persist the sidecars on close. Copy just the checkpointed fixture.
    let closed = home + "/closed"
    let dir = closed + "/.gemini/antigravity"
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    try FileManager.default.copyItem(atPath: path, toPath: dir + "/conversation_summaries.db")
    check(AntigravityInfo.lookup(row, root: closed), info)
    check(try FileManager.default.contentsOfDirectory(atPath: dir), ["conversation_summaries.db"])
}
try testAntigravityInfo()

func testCodexInfo() throws {
    requireTempHome()
    let fm = FileManager.default
    let dir = home + "/.codex"
    try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let path = dir + "/state_5.sqlite"
    func makeDB(_ path: String, _ sql: String) throws {
        var db: OpaquePointer?
        check(sqlite3_open(path, &db), SQLITE_OK)
        check(sqlite3_exec(db, "CREATE TABLE threads (id TEXT PRIMARY KEY, name TEXT, title TEXT); " + sql, nil, nil, nil), SQLITE_OK)
        check(sqlite3_close(db), SQLITE_OK)
    }
    // `name` is the confirmed session name; `title` is the first prompt and must never surface.
    try makeDB(path, """
        INSERT INTO threads VALUES ('alpha', '  已命名会话甲  ', '首条提示词不可见');
        INSERT INTO threads VALUES ('beta', '会话乙', '另一条提示词');
        INSERT INTO threads VALUES ('prompt-only', NULL, '纯提示词');
        """)
    let store = Store()
    func event(_ id: String, _ kind: Event.Kind, workspace: String, title: String? = nil) -> Event {
        var e = Event(agent: .codex, id: id, event: kind)
        e.workspace = workspace; e.title = title
        return e
    }
    func lookup(_ row: Session) -> CodexInfo? { CodexInfo.lookup(row, root: home) }
    store.apply(event("alpha", .working, workspace: "file:///tmp/Project%20A", title: "宿主提示词"))
    store.apply(event("beta", .pending, workspace: "/tmp/Project B"))
    let rowA = store.sessions["codex:alpha"]!, rowB = store.sessions["codex:beta"]!
    // Before backfill there is no name; first line is always the workspace directory,
    // never the hook title (which may be a prompt).
    check(store.sessions["codex:alpha"]?.chatTitle, nil)
    check(rowA.project, "Project A")
    check(rowA.detail, "")
    // A missing id / absent db returns nil: fall back to tool/status.
    store.apply(event("not-in-db", .working, workspace: "/tmp/Project D"))
    check(lookup(store.sessions["codex:not-in-db"]!), nil)
    store.apply(event("prompt-only", .working, workspace: "/tmp/Project C"))
    let rowC = store.sessions["codex:prompt-only"]!
    // A matched row with a NULL name is an explicit "cleared" result, distinct from
    // an absent record: it must be reported so a stale title can be removed, while
    // the prompt in `title` is never surfaced.
    let infoC = lookup(rowC)
    check(infoC, CodexInfo(name: nil))
    check(rowC.chatTitle, nil)
    store.updateCodexInfo(infoC, for: rowC)
    check(store.sessions["codex:prompt-only"]?.chatTitle, nil)
    var withTool = event("prompt-only", .tool_start, workspace: "/tmp/Project C")
    withTool.tool = "bash"; withTool.summary = "思考中"
    store.apply(withTool)
    check(store.sessions["codex:prompt-only"]?.detail, "bash · 思考中")
    // Two sessions never cross: exact id lookup and backfill.
    check(lookup(rowA)?.name, "已命名会话甲")
    check(lookup(rowB)?.name, "会话乙")
    store.updateCodexInfo(lookup(rowA)!, for: rowA)
    store.updateCodexInfo(lookup(rowB)!, for: rowB)
    check(store.sessions["codex:alpha"]?.chatTitle, "已命名会话甲")
    check(store.sessions["codex:beta"]?.chatTitle, "会话乙")
    check(store.sessions["codex:alpha"]?.project, "Project A")
    check(store.sessions["codex:beta"]?.project, "Project B")
    check(store.sessions["codex:alpha"]?.detail, "已命名会话甲")
    // Pending/error priority is preserved; a named card keeps running status.
    check(store.ordered.map(\.status), [.pending, .running, .running, .running])
    check(store.ordered.first?.chatTitle, "会话乙")
    check(store.ordered.first?.detail, "会话乙")
    // A stale backfill keyed to an older row cannot overwrite a newer turn.
    var newer = event("alpha", .tool_start, workspace: "file:///tmp/Project%20A")
    newer.tool = "swift"; newer.ts = (rowA.timestamp ?? 0) + 1000
    store.apply(newer, now: rowA.updated.addingTimeInterval(1))
    let currentA = store.sessions["codex:alpha"]!
    check(currentA.updated > rowA.updated, true)
    store.updateCodexInfo(CodexInfo(name: "过期回填"), for: rowA)
    check(store.sessions["codex:alpha"]?.chatTitle, "已命名会话甲")
    // An older state db must not shadow the newest one.
    try makeDB(dir + "/state_4.sqlite", "INSERT INTO threads VALUES ('alpha', '旧版名称', '旧提示词');")
    check(lookup(currentA)?.name, "已命名会话甲")
    // Rename is picked up by a fresh exact-id lookup, not by polling.
    var db: OpaquePointer?
    check(sqlite3_open(path, &db), SQLITE_OK)
    check(sqlite3_exec(db, "UPDATE threads SET name = '会话甲改名' WHERE id = 'alpha';", nil, nil, nil), SQLITE_OK)
    check(sqlite3_close(db), SQLITE_OK)
    let renamed = lookup(store.sessions["codex:alpha"]!)!
    check(renamed.name, "会话甲改名")
    store.updateCodexInfo(renamed, for: store.sessions["codex:alpha"]!)
    check(store.sessions["codex:alpha"]?.chatTitle, "会话甲改名")
    // Clearing the confirmed name must drop the old title. state_4 still holds
    // '旧版名称', so this also proves no fallback to an older state db.
    check(sqlite3_open(path, &db), SQLITE_OK)
    check(sqlite3_exec(db, "UPDATE threads SET name = NULL WHERE id = 'alpha';", nil, nil, nil), SQLITE_OK)
    check(sqlite3_close(db), SQLITE_OK)
    let cleared = lookup(store.sessions["codex:alpha"]!)
    check(cleared, CodexInfo(name: nil))
    store.updateCodexInfo(cleared, for: store.sessions["codex:alpha"]!)
    check(store.sessions["codex:alpha"]?.chatTitle, nil)
    precondition(!(store.sessions["codex:alpha"]?.detail ?? "").contains("会话甲改名"))
    // A later rename is picked up again by the same exact-id re-read.
    check(sqlite3_open(path, &db), SQLITE_OK)
    check(sqlite3_exec(db, "UPDATE threads SET name = '再次命名' WHERE id = 'alpha';", nil, nil, nil), SQLITE_OK)
    check(sqlite3_close(db), SQLITE_OK)
    store.updateCodexInfo(lookup(store.sessions["codex:alpha"]!), for: store.sessions["codex:alpha"]!)
    check(store.sessions["codex:alpha"]?.chatTitle, "再次命名")
    // A malformed id never reaches SQLite; a corrupt db falls back instead of guessing.
    let injected = Session(id: "codex:' OR 1=1 --", agent: .codex, status: .running, since: rowA.since, updated: rowA.updated)
    check(lookup(injected), nil)
    try fm.removeItem(atPath: dir + "/state_4.sqlite")
    try Data("not a database".utf8).write(to: URL(fileURLWithPath: path))
    check(lookup(store.sessions["codex:alpha"]!), nil)
}
try testCodexInfo()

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
    s.approvalDelay = 0.01 // shrink any timer-based approval guess for a fast regression
    func emit(_ event: Event.Kind, _ tool: String = "run_command", _ call: String = "1") {
        var e = Event(agent: .antigravity, id: "a", event: event)
        e.tool = tool; e.call_id = call
        s.apply(e)
    }
    func advance() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    // An explicit question tool is a real wait signal, not a timeout guess.
    emit(.tool_start, "ask_question")
    check(s.ordered.first?.summary, "等待回答问题")
    emit(.tool_end)
    check(s.ordered.first?.status, .running)
    // Regression: agy has no approval hook. Let the old approvalDelay elapse with no
    // tool_end; a slow tool must stay running, never be guessed as "疑似等待审批".
    for tool in ["run_command", "write_file", "edit_file", "call_mcp_tool", "browser_open", "mcp_custom"] {
        emit(.tool_start, tool, "slow")
        advance()
        check(s.ordered.first?.status, .running)
        check(s.ordered.first?.summary, nil)
        check(s.ordered.first?.tool, tool)
        emit(.tool_end, tool, "slow")
        check(s.ordered.first?.status, .running)
    }
    // A real pending event still notifies.
    var p = Event(agent: .antigravity, id: "a", event: .pending)
    p.summary = "等待审批"
    s.apply(p)
    check(s.ordered.first?.status, .pending)
    check(s.ordered.first?.summary, "等待审批")
    s.apply(Event(agent: .antigravity, id: "a", event: .done))
    check(s.ordered.first?.status, .done)
}
testApproval()
// codex-wait-regression:start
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
    // A real Codex wait (blocking questionnaire) is visible and alerts.
    emit("a", .pending, tool: "request_user_input", call: "q1")
    check(s.sessions["codex:a"]?.status, .pending)
    check(notices.first, .pending)
    // Answering resumes work: no pending residual.
    emit("a", .tool_end, tool: "request_user_input", call: "q1")
    check(s.sessions["codex:a"]?.status, .running)
    check(s.sessions["codex:a"]?.summary, nil)
    // A subsequent wait followed by completion ends cleanly.
    emit("b", .pending, tool: "request_user_input", call: "q2")
    check(s.sessions["codex:b"]?.status, .pending)
    emit("b", .done)
    check(s.sessions["codex:b"]?.status, .done)
    // A wait followed by interruption is archived.
    emit("c", .pending, tool: "request_user_input", call: "q3")
    check(s.sessions["codex:c"]?.status, .pending)
    emit("c", .session_end)
    check(s.sessions["codex:c"] == nil, true)
    // Non-Codex explicit pending still alerts.
    var claude = Event(agent: .claude, id: "claude-wait", event: .pending)
    claude.ts = t; t += 1
    s.apply(claude)
    check(s.sessions[claude.key]?.status, .pending)
}
testCodexWaitRegression()
// codex-wait-regression:end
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
    // A new turn makes a fresh card; a repeated terminal edge alone no longer
    // resurrects the one archived while the host was in front (universal dedupe).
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
    store.apply(next); store.apply(done) // stale completion must not replace the next turn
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
testFocus()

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
    // userPromptSubmitted starts a fresh round after a previous stop.
    emit(.working)
    check(store.sessions["copilot:cp"]?.status, .running)
    emit(.done)
    check(store.sessions["copilot:cp"]?.status, .done)
    check(store.counts, [0, 0, 1])
}
testCopilotResubmit()

func testDuplicateAntigravityDone() {
    let store = Store()
    store.activate([])
    let now = Int64(Date().timeIntervalSince1970 * 1000)
    func event(_ id: String, _ kind: Event.Kind, ts: Int64) -> Event {
        var e = Event(agent: .antigravity, id: id, event: kind)
        e.ts = ts
        e.host_app = "Antigravity"
        e.workspace = "/tmp/kura"
        e.title = "重复完成"
        return e
    }
    // A second Stop for the same turn must not resurrect a card already dismissed.
    store.activate(["antigravity"])
    store.apply(event("gone", .done, ts: now))
    check(store.counts, [0,0,0])
    store.activate([])
    store.apply(event("gone", .done, ts: now + 1))
    check(store.counts, [0,0,0])

    // A duplicate Stop while the unread card is displayed must not invalidate the
    // snapshot the user clicks: agy emits multiple terminal events per turn (main
    // Stop + background tasks), and archiveOpened matches status/updated/timestamp.
    store.apply(event("card", .working, ts: now + 2))
    store.apply(event("card", .done, ts: now + 3))
    let card = store.ordered[0]
    check(card.status, .done)
    store.apply(event("card", .done, ts: now + 4))
    check(store.ordered[0].generation, card.generation)
    store.archiveOpened(card)
    check(store.counts, [0,0,0])

    // A real new turn always emits activity first; its completion must not be
    // suppressed by the previous turn's terminal state.
    store.apply(event("next", .working, ts: now + 10))
    store.apply(event("next", .done, ts: now + 11))
    check(store.counts, [0,0,1])
    store.archive("antigravity:next")

    // Repeated error events must obey the same idempotence rule as done: dismiss
    // the alert explicitly, then a later duplicate must not resurrect it.
    store.apply(event("err", .error, ts: now + 20))
    check(store.counts, [0,1,0])
    store.archive("antigravity:err")
    check(store.counts, [0,0,0])
    store.apply(event("err", .error, ts: now + 21))
    check(store.counts, [0,0,0])

    // A different terminal outcome for the same session is a real state change.
    store.apply(event("switch", .done, ts: now + 30))
    store.apply(event("switch", .error, ts: now + 31))
    check(store.ordered[0].status, .error)
    // A replayed older terminal must not flip the newer outcome or generation.
    let stable = store.ordered[0]
    store.apply(event("switch", .done, ts: now + 30))
    check(store.ordered[0].status, .error)
    check(store.ordered[0].generation, stable.generation)
}
testDuplicateAntigravityDone()

// The duplicate terminal / late-settling pattern is universal: any harness can emit
// two terminal events for one turn, so the idempotence guard must not be agent-specific.
func testDuplicateTerminalAllAgents() {
    let now = Int64(Date().timeIntervalSince1970 * 1000)
    for agent in Agent.allCases {
        let store = Store()
        store.activate([])
        func event(_ id: String, _ kind: Event.Kind, ts: Int64) -> Event {
            var e = Event(agent: agent, id: id, event: kind)
            e.ts = ts
            e.host_app = "TestHost"
            e.workspace = "/tmp/all"
            return e
        }
        // Duplicate done after dismissal must not resurrect the card.
        store.activate(["testhost"])
        store.apply(event("gone", .done, ts: now))
        check(store.counts, [0,0,0])
        store.activate([])
        store.apply(event("gone", .done, ts: now + 1))
        precondition(store.counts == [0,0,0], "\(agent) duplicate done resurrected")
        // Duplicate terminal while displayed must not invalidate the clicked snapshot.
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
    }
}
testDuplicateTerminalAllAgents()

// background-rpc-regression:start
func testBackgroundPi() {
    let store = Store()
    let t0 = Date()
    store.backgroundArchive = 5
    check(store.backgroundArchive, 5)
    check(BackgroundArchive.options.map(\.value), [0, 5, 15, 30, 60, -1])
    check(BackgroundArchive.defaultValue, 5)
    func event(_ id: String, _ kind: Event.Kind, background: Bool? = true, ts: Int64 = 1) -> Event {
        var e = Event(agent: .pi, id: id, event: kind)
        e.background = background
        e.ts = ts
        e.host_app = "com.apple.Terminal"
        e.workspace = "/tmp/pi"
        return e
    }
    // Background Pi completion stays visible when the host becomes foreground,
    // is marked with a badge, keeps the three counts, and is silent by default.
    store.activate(["com.apple.terminal"])
    store.apply(event("bg", .working, ts: 1), now: t0)
    store.apply(event("bg", .done, ts: 2), now: t0.addingTimeInterval(1))
    check(store.counts, [0, 0, 1])
    store.activate(["com.apple.terminal"])
    check(store.counts, [0, 0, 1])
    let done = store.sessions["pi:bg"]!
    check(done.background, true)
    check(done.backgroundBadge, "后台")
    check(done.defaultSilent, true)
    check(done.autoArchiveAt, t0.addingTimeInterval(6))
    // Duplicate completion keeps the original deadline (no renewal).
    let duplicate = event("bg", .done, ts: 3)
    store.apply(duplicate, now: t0.addingTimeInterval(4))
    check(store.sessions["pi:bg"]?.autoArchiveAt, t0.addingTimeInterval(6))
    // Before the 5-second deadline the card remains.
    store.expire(now: t0.addingTimeInterval(5.9))
    check(store.counts, [0, 0, 1])
    // Pi exiting keeps the scheduled archive; it cannot leave a permanent card.
    store.apply(event("bg", .session_end, ts: 4), now: t0.addingTimeInterval(5.95))
    check(store.counts, [0, 0, 1])
    store.expire(now: t0.addingTimeInterval(6))
    check(store.counts, [0, 0, 0])

    // A new activity cancels the old countdown promptly; old timer cannot archive it.
    store.apply(event("turn", .working, ts: 10), now: t0)
    store.apply(event("turn", .done, ts: 11), now: t0.addingTimeInterval(1))
    store.apply(event("turn", .working, ts: 12), now: t0.addingTimeInterval(2))
    check(store.sessions["pi:turn"]?.autoArchiveAt, nil)
    store.expire(now: t0.addingTimeInterval(6))
    check(store.sessions["pi:turn"]?.status, .running)
    store.apply(event("turn", .done, ts: 13), now: t0.addingTimeInterval(10))
    check(store.sessions["pi:turn"]?.autoArchiveAt, t0.addingTimeInterval(15))
    store.expire(now: t0.addingTimeInterval(14.9))
    check(store.sessions["pi:turn"]?.status, .done)
    store.expire(now: t0.addingTimeInterval(15))
    check(store.sessions["pi:turn"] == nil, true)

    // Errors and pending never get the short background countdown; they still alert
    // and remain until manually closed (or the ordinary alert lifecycle).
    store.apply(event("err", .working, ts: 20), now: t0)
    store.apply(event("err", .error, ts: 21), now: t0)
    check(store.sessions["pi:err"]?.autoArchiveAt, nil)
    check(store.sessions["pi:err"]?.defaultSilent, false)
    store.expire(now: t0.addingTimeInterval(3600))
    check(store.sessions["pi:err"]?.status, .error)
    store.apply(event("wait", .pending, ts: 22), now: t0)
    check(store.sessions["pi:wait"]?.autoArchiveAt, nil)
    // No short background countdown; pending keeps the ordinary quiet-archive timeout.
    store.expire(now: t0.addingTimeInterval(60))
    check(store.sessions["pi:wait"]?.status, .pending)
    // session_end after an error/pending must not pretend it was a normal completion.
    store.apply(event("err", .session_end, ts: 23), now: t0.addingTimeInterval(3601))
    check(store.sessions["pi:err"]?.status, .error)
    store.archive("pi:err"); store.archive("pi:wait")
    check(store.counts, [0, 0, 0])

    // Immediate archives at once; never keeps the card indefinitely.
    store.backgroundArchive = 0
    store.apply(event("now", .working, ts: 30), now: t0)
    store.apply(event("now", .done, ts: 31), now: t0)
    check(store.sessions["pi:now"] == nil, true)
    store.backgroundArchive = -1
    store.apply(event("never", .working, ts: 40), now: t0)
    store.apply(event("never", .done, ts: 41), now: t0)
    check(store.sessions["pi:never"]?.autoArchiveAt, nil)
    store.expire(now: t0.addingTimeInterval(100000))
    check(store.sessions["pi:never"]?.status, .done)
    store.archive("pi:never")

    // Switching the persisted preference re-evaluates existing background completions.
    store.backgroundArchive = 5
    store.apply(event("pref", .working, ts: 50), now: t0)
    store.apply(event("pref", .done, ts: 51), now: t0)
    store.backgroundArchive = 0
    check(store.sessions["pi:pref"] == nil, true)
    check(store.backgroundArchive, 0)

    // Ordinary Pi, unknown/absent background, and other agents keep prior behavior:
    // foreground completion archives, and no background countdown or badge appears.
    store.backgroundArchive = 5
    store.activate(["com.apple.terminal"])
    let plainPi = event("plain", .done, background: false, ts: 60)
    store.apply(plainPi, now: t0)
    check(store.sessions["pi:plain"] == nil, true)
    let omitted = event("omitted", .done, background: nil, ts: 61)
    store.apply(omitted, now: t0)
    check(store.sessions["pi:omitted"] == nil, true)
    var other = Event(agent: .claude, id: "c", event: .done)
    other.ts = 62; other.host_app = "com.apple.Terminal"; other.background = true
    store.apply(other, now: t0)
    check(store.sessions["claude:c"] == nil, true)
    store.activate([])
    var visiblePi = event("plain", .working, background: nil, ts: 63)
    store.apply(visiblePi, now: t0)
    visiblePi.event = .done; visiblePi.ts = 64
    store.apply(visiblePi, now: t0.addingTimeInterval(1))
    let row = store.sessions["pi:plain"]!
    check(row.background, false)
    check(row.backgroundBadge, nil)
    check(row.defaultSilent, false)
    check(row.autoArchiveAt, nil)
    store.expire(now: t0.addingTimeInterval(1000))
    check(store.sessions["pi:plain"]?.status, .done)
    store.archive("pi:plain")

    // Same session id switching from RPC to ordinary/unknown mode must not keep the
    // background auto-archive or badge; a folded child event keeps the parent's mode.
    store.backgroundArchive = 5
    store.activate(["com.apple.terminal"])
    store.apply(event("switch", .working, background: true, ts: 70), now: t0)
    store.apply(event("switch", .done, background: true, ts: 71), now: t0.addingTimeInterval(1))
    check(store.sessions["pi:switch"]?.background, true)
    check(store.sessions["pi:switch"]?.autoArchiveAt, t0.addingTimeInterval(6))
    // Folded child event (background nil) must not clear the parent's background mode.
    store.apply(event("switch", .working, background: nil, ts: 72), now: t0.addingTimeInterval(2))
    check(store.sessions["pi:switch"]?.background, true)
    // Same id now reports an ordinary interactive completion: no background countdown,
    // and the foreground host archives it like any other ordinary Pi card.
    store.apply(event("switch", .working, background: false, ts: 73), now: t0.addingTimeInterval(3))
    check(store.sessions["pi:switch"]?.background, false)
    check(store.sessions["pi:switch"]?.autoArchiveAt, nil)
    store.apply(event("switch", .done, background: false, ts: 74), now: t0.addingTimeInterval(4))
    check(store.sessions["pi:switch"] == nil, true)
    // Unknown mode roots also report explicit background:false from the Pi probe,
    // which clears the countdown without turning it into a foreground archive.
    store.activate([])
    store.apply(event("switch2", .working, background: true, ts: 80), now: t0)
    store.apply(event("switch2", .done, background: true, ts: 81), now: t0.addingTimeInterval(1))
    check(store.sessions["pi:switch2"]?.autoArchiveAt, t0.addingTimeInterval(6))
    store.apply(event("switch2", .working, background: false, ts: 82), now: t0.addingTimeInterval(2))
    check(store.sessions["pi:switch2"]?.background, false)
    check(store.sessions["pi:switch2"]?.autoArchiveAt, nil)
    store.apply(event("switch2", .done, background: false, ts: 83), now: t0.addingTimeInterval(3))
    check(store.sessions["pi:switch2"]?.autoArchiveAt, nil)
    check(store.sessions["pi:switch2"]?.defaultSilent, false)
    store.expire(now: t0.addingTimeInterval(6))
    check(store.sessions["pi:switch2"]?.status, .done)
    store.archive("pi:switch2")
    // A folded child event cannot change an interactive parent card into background;
    // the root completion carries explicit background:false.
    store.apply(event("parent", .working, background: false, ts: 90), now: t0)
    store.apply(event("parent", .tool_start, background: nil, ts: 91), now: t0.addingTimeInterval(1))
    check(store.sessions["pi:parent"]?.background, false)
    store.apply(event("parent", .done, background: false, ts: 92), now: t0.addingTimeInterval(2))
    check(store.sessions["pi:parent"]?.background, false)
    check(store.sessions["pi:parent"]?.autoArchiveAt, nil)
    store.archive("pi:parent")
    // A folded child tool activity leaves the background parent mode intact but cancels
    // the previous countdown; the next root RPC completion starts a fresh 5s countdown.
    store.activate([])
    store.apply(event("parentbg", .working, background: true, ts: 93), now: t0)
    store.apply(event("parentbg", .done, background: true, ts: 94), now: t0.addingTimeInterval(1))
    check(store.sessions["pi:parentbg"]?.autoArchiveAt, t0.addingTimeInterval(6))
    store.apply(event("parentbg", .tool_start, background: nil, ts: 95), now: t0.addingTimeInterval(2))
    check(store.sessions["pi:parentbg"]?.background, true)
    check(store.sessions["pi:parentbg"]?.backgroundBadge, "后台")
    check(store.sessions["pi:parentbg"]?.autoArchiveAt, nil)
    store.apply(event("parentbg", .done, background: true, ts: 96), now: t0.addingTimeInterval(3))
    check(store.sessions["pi:parentbg"]?.background, true)
    check(store.sessions["pi:parentbg"]?.backgroundBadge, "后台")
    check(store.sessions["pi:parentbg"]?.autoArchiveAt, t0.addingTimeInterval(8))
    store.expire(now: t0.addingTimeInterval(6))
    check(store.sessions["pi:parentbg"] != nil, true)
    store.expire(now: t0.addingTimeInterval(8))
    check(store.sessions["pi:parentbg"] == nil, true)
    // An RPC completion whose exit reports an interactive/unknown mode loses the
    // background countdown instead of auto-archiving as background.
    store.apply(event("exit", .working, background: true, ts: 100), now: t0)
    store.apply(event("exit", .done, background: true, ts: 101), now: t0.addingTimeInterval(1))
    store.apply(event("exit", .session_end, background: false, ts: 102), now: t0.addingTimeInterval(2))
    check(store.sessions["pi:exit"]?.background, false)
    check(store.sessions["pi:exit"]?.autoArchiveAt, nil)
    store.expire(now: t0.addingTimeInterval(6))
    check(store.sessions["pi:exit"]?.status, .done)
    store.archive("pi:exit")
    // RPC exit with no mode report keeps the original background deadline.
    store.apply(event("exit2", .working, background: true, ts: 110), now: t0)
    store.apply(event("exit2", .done, background: true, ts: 111), now: t0.addingTimeInterval(1))
    store.apply(event("exit2", .session_end, background: nil, ts: 112), now: t0.addingTimeInterval(2))
    check(store.sessions["pi:exit2"]?.background, true)
    check(store.sessions["pi:exit2"]?.autoArchiveAt, t0.addingTimeInterval(6))
    store.expire(now: t0.addingTimeInterval(6))
    check(store.sessions["pi:exit2"] == nil, true)
}
testBackgroundPi()
// background-rpc-regression:end

// Real single timer regression: default 5s background deadline fires on the main queue,
// and cancelling/replacing a completion uses one timer without polling.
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
    advance(0.05)
    check(store.counts, [0, 0, 1])
    advance(0.25)
    check(store.counts, [0, 0, 0])
    // New activity before the deadline cancels the old timer.
    store.apply(event(.working, ts: 3))
    store.apply(event(.done, ts: 4))
    advance(0.05)
    store.apply(event(.working, ts: 5))
    advance(0.3)
    check(store.sessions["pi:timer"]?.status, .running)
    store.apply(event(.session_end, ts: 6))
    check(store.sessions["pi:timer"] == nil, true)
}
testBackgroundTimer()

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
testSocketPressure()

func testRegistryPathBounds() throws {
    requireTempHome()
    let fm = FileManager.default
    let resources = URL(fileURLWithPath: fm.currentDirectoryPath)
    // Existing prefixes must canonicalize /private aliases identically even when the
    // remaining config directories do not exist yet.
    for (privatePath, plainPath) in [("/private/var/folders", "/var/folders"), ("/private/tmp", "/tmp")] {
        precondition(fm.fileExists(atPath: privatePath) && fm.fileExists(atPath: plainPath))
        let a = Registry.canonicalPath(privatePath + "/agent-island-missing/config")
        let b = Registry.canonicalPath(plainPath + "/agent-island-missing/config")
        check(a, b)
        precondition(a?.hasPrefix("/private/") == true)
    }
    func alternatePath(_ path: String) -> String? {
        if path.hasPrefix("/private/var/") || path.hasPrefix("/private/tmp/") { return String(path.dropFirst("/private".count)) }
        if path.hasPrefix("/var/") || path.hasPrefix("/tmp/") { return "/private" + path }
        return nil
    }
    // A symlinked root with missing config parents must still connect and disconnect.
    let realRoot = home + "/registry-alias-real"
    let linkRoot = home + "/registry-alias-link"
    try fm.createDirectory(atPath: realRoot, withIntermediateDirectories: true)
    try fm.createSymbolicLink(atPath: linkRoot, withDestinationPath: realRoot)
    let linked = Registry(root: linkRoot, resources: resources)
    try linked.change(.claude, remove: false)
    check(linked.connected(.claude), true)
    precondition(fm.fileExists(atPath: realRoot + "/.claude/settings.json"))
    try linked.change(.claude, remove: true)
    precondition(!fm.fileExists(atPath: realRoot + "/.claude/settings.json"))
    // Exercise both /private/var and /var spellings of the same temporary HOME when available.
    if let aliasHome = alternatePath(home) {
        for (name, first, second) in [("private-first", home, aliasHome), ("var-first", aliasHome, home)] {
            let real = home + "/registry-alias-" + name
            let aliasPath = aliasHome + "/registry-alias-" + name
            try fm.createDirectory(atPath: real, withIntermediateDirectories: true)
            let firstRoot = first == home ? real : aliasPath
            let secondRoot = second == home ? real : aliasPath
            let a = Registry(root: firstRoot, resources: resources)
            try a.change(.codex, remove: false)
            check(a.connected(.codex), true)
            precondition(fm.fileExists(atPath: real + "/.codex/hooks.json"))
            let b = Registry(root: secondRoot, resources: resources)
            check(b.connected(.codex), true)
            try b.change(.codex, remove: true)
            precondition(!fm.fileExists(atPath: real + "/.codex/hooks.json"))
            check(a.connected(.codex), false)
        }
    }
    // External symlinks in the config or receipt parent must still be rejected.
    let bounded = home + "/registry-bounds"
    let outside = home + "/registry-outside"
    try fm.createDirectory(atPath: bounded, withIntermediateDirectories: true)
    try fm.createDirectory(atPath: outside, withIntermediateDirectories: true)
    try fm.createSymbolicLink(atPath: bounded + "/.claude", withDestinationPath: outside)
    let guarded = Registry(root: bounded, resources: resources)
    do { try guarded.change(.claude, remove: false); fatalError("external config symlink accepted") } catch {
        precondition(error.localizedDescription.contains("配置目录不在用户目录中"))
    }
    precondition(!fm.fileExists(atPath: outside + "/settings.json"))
    try fm.removeItem(atPath: bounded + "/.claude")
    try fm.createSymbolicLink(atPath: bounded + "/.notch-island", withDestinationPath: outside)
    do { try guarded.change(.claude, remove: false); fatalError("external receipt symlink accepted") } catch {
        precondition(error.localizedDescription.contains("配置目录不在用户目录中"))
    }
    precondition(!fm.fileExists(atPath: outside + "/install"))
    // Final config file symlinks are rejected by lstat.
    try fm.removeItem(atPath: bounded + "/.notch-island")
    try fm.createDirectory(atPath: bounded + "/.claude", withIntermediateDirectories: true)
    let target = outside + "/target.json"
    try Data("{}\n".utf8).write(to: URL(fileURLWithPath: target))
    try fm.createSymbolicLink(atPath: bounded + "/.claude/settings.json", withDestinationPath: target)
    do { try guarded.change(.claude, remove: false); fatalError("config file symlink accepted") } catch {
        precondition(error.localizedDescription.contains("拒绝覆盖链接"))
    }
    check(try Data(contentsOf: URL(fileURLWithPath: target)), Data("{}\n".utf8))
}
try testRegistryPathBounds()

func testProbeAndAttach() throws {
    requireTempHome()
    let fm = FileManager.default
    let root = home + "/probe-root"
    try fm.createDirectory(atPath: root + "/Applications", withIntermediateDirectories: true)
    func makeApp(_ path: String, helper: String) throws -> URL {
        try fm.createDirectory(atPath: path + "/Contents/Helpers", withIntermediateDirectories: true)
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>CFBundleIdentifier</key><string>local.agent-island</string></dict></plist>
        """
        try Data(plist.utf8).write(to: URL(fileURLWithPath: path + "/Contents/Info.plist"))
        let helperPath = path + Probe.helperSuffix
        try Data(helper.utf8).write(to: URL(fileURLWithPath: helperPath))
        precondition(chmod(helperPath, 0o755) == 0)
        return URL(fileURLWithPath: path)
    }
    let app = try makeApp(root + "/Applications/Agent Island.app", helper: "#!/bin/sh\n# v1\n")
    let probe = Probe(root: root)
    let reg = Registry(root: root, resources: URL(fileURLWithPath: fm.currentDirectoryPath))
    check(probe.inspect(app: app), .missing)
    precondition(!fm.fileExists(atPath: probe.link.path))

    // Wrong location (Downloads, AppTranslocation) refuses before touching host config or probe.
    let downloads = try makeApp(root + "/Downloads/Agent Island.app", helper: "#!/bin/sh\n")
    do { try reg.attach(.claude, appURL: downloads); fatalError("wrong location accepted") } catch {
        precondition(error.localizedDescription.contains("应用程序"))
    }
    precondition(!fm.fileExists(atPath: reg.config(.claude).path))
    precondition(!fm.fileExists(atPath: probe.link.path))
    let translocated = try makeApp(root + "/AppTranslocation/ABC/Agent Island.app", helper: "#!/bin/sh\n")
    if case .wrongLocation(let message) = probe.inspect(app: translocated) {
        precondition(message.contains("AppTranslocation") || message.contains("临时"))
        precondition(message.contains("不是安全拦截"))
    } else { fatalError("AppTranslocation accepted") }

    // Install-location guidance is separate from Gatekeeper; only GUI bundle launches show it.
    check(probe.installIssue(app: downloads), .unstable(downloads.standardizedFileURL.path))
    check(probe.installIssue(app: translocated), .translocated)
    if let guide = probe.launchGuidance(app: translocated, isBundle: true, isTest: false) {
        precondition(guide.title.contains("应用程序"))
        precondition(guide.message.contains("AppTranslocation"))
        precondition(guide.message.contains("不是安全拦截"))
        precondition(guide.message.contains("/Applications"))
        precondition(guide.message.contains("~/Applications"))
        precondition(guide.message.contains("隐私与安全性"))
        precondition(guide.message.contains("仍要打开"))
        precondition(guide.message.contains("不会自动放行"))
        precondition(guide.openPrivacyTitle.contains("隐私与安全性"))
    } else { fatalError("missing install guidance") }
    if let guide = probe.launchGuidance(app: downloads, isBundle: true, isTest: false) {
        precondition(guide.message.contains("下载或临时目录"))
        precondition(guide.message.contains("不是安全拦截"))
    } else { fatalError("missing download guidance") }
    precondition(probe.launchGuidance(app: translocated, isBundle: false, isTest: false) == nil)
    precondition(probe.launchGuidance(app: translocated, isBundle: true, isTest: true) == nil)
    precondition(probe.launchGuidance(app: app, isBundle: true, isTest: false) == nil)
    check(InstallGuide.privacySecurityLink, "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension")
    precondition(InstallGuide.manualPrivacyPath.contains("隐私与安全性"))
    let tempApp = try makeApp(root + "/tmp/Agent Island.app", helper: "#!/bin/sh\n")
    if case .unstable = probe.installIssue(app: tempApp) {} else { fatalError("temporary path accepted") }

    // Missing probe is created only on explicit ensure/attach, and remains valid after same-location update.
    check(try probe.ensure(app: app), true)
    check(probe.inspect(app: app), .ready)
    let expectedTarget = (Registry.canonicalPath(app.path) ?? app.path) + Probe.helperSuffix
    check(try fm.destinationOfSymbolicLink(atPath: probe.link.path), expectedTarget)
    check(try probe.ensure(app: app), false)
    try Data("#!/bin/sh\n# v2\n".utf8).write(to: URL(fileURLWithPath: expectedTarget))
    precondition(chmod(expectedTarget, 0o755) == 0)
    check(probe.inspect(app: app), .ready)
    check(try fm.destinationOfSymbolicLink(atPath: probe.link.path), expectedTarget)

    // Attach backs up host config; detach restores it and removes only the owned probe when idle.
    try fm.createDirectory(atPath: root + "/.claude", withIntermediateDirectories: true)
    let original = Data("{\"keep\":true}\n".utf8)
    let claude = reg.config(.claude)
    try original.write(to: claude)
    try reg.attach(.claude, appURL: app)
    precondition(reg.connected(.claude))
    check(try Data(contentsOf: URL(fileURLWithPath: claude.path + ".bak-agent-island")), original)
    try reg.detach(.claude, appURL: app)
    check(try Data(contentsOf: claude), original)
    precondition(!fm.fileExists(atPath: probe.link.path))

    // Unknown regular file is never overwritten and attach leaves host config absent.
    try fm.createDirectory(atPath: probe.binDir, withIntermediateDirectories: true)
    let sentinel = Data("unknown hook file\n".utf8)
    try sentinel.write(to: URL(fileURLWithPath: probe.link.path))
    precondition(chmod(probe.link.path, 0o755) == 0)
    if case .conflict = probe.inspect(app: app) {} else { fatalError("unknown file accepted") }
    do { try reg.attach(.codex, appURL: app); fatalError("unknown file overwritten") } catch {}
    check(try Data(contentsOf: URL(fileURLWithPath: probe.link.path)), sentinel)
    precondition(!fm.fileExists(atPath: reg.config(.codex).path))

    // External symlink is not followed or overwritten.
    try fm.removeItem(atPath: probe.link.path)
    let outside = root + "/outside-hook"
    try Data("outside\n".utf8).write(to: URL(fileURLWithPath: outside))
    try fm.createSymbolicLink(atPath: probe.link.path, withDestinationPath: outside)
    if case .conflict = probe.inspect(app: app) {} else { fatalError("external symlink accepted") }
    do { try reg.attach(.codex, appURL: app); fatalError("external symlink overwritten") } catch {}
    check(try fm.destinationOfSymbolicLink(atPath: probe.link.path), outside)
    check(probe.removeIfOwned(app: app), false)
    precondition(!fm.fileExists(atPath: reg.config(.codex).path))

    // External symlink literals under /tmp and /private/tmp are still unknown, not temporary app helpers.
    for literal in ["/tmp/agent-island-outside-hook", "/private/tmp/agent-island-outside-hook"] {
        try fm.removeItem(atPath: probe.link.path)
        try fm.createSymbolicLink(atPath: probe.link.path, withDestinationPath: literal)
        if case .conflict = probe.inspect(app: app) {} else { fatalError("external symlink accepted: \(literal)") }
        do { try reg.attach(.codex, appURL: app); fatalError("external symlink overwritten: \(literal)") } catch {}
        check(try fm.destinationOfSymbolicLink(atPath: probe.link.path), literal)
        check(probe.removeIfOwned(app: app), false)
        precondition(!fm.fileExists(atPath: reg.config(.codex).path))
    }

    // Symlinks to temporary/translocated or missing app helpers are reported and left intact.
    for target in [root + "/AppTranslocation/OLD/Agent Island.app" + Probe.helperSuffix,
                   root + "/Applications/Missing.app" + Probe.helperSuffix,
                   "/tmp/Agent Island.app" + Probe.helperSuffix,
                   "/private/tmp/Agent Island.app" + Probe.helperSuffix] {
        try fm.removeItem(atPath: probe.link.path)
        try fm.createSymbolicLink(atPath: probe.link.path, withDestinationPath: target)
        if case .damaged = probe.inspect(app: app) {} else { fatalError("damaged link accepted: \(target)") }
        do { try reg.attach(.codex, appURL: app); fatalError("damaged link overwritten") } catch {}
        check(try fm.destinationOfSymbolicLink(atPath: probe.link.path), target)
        precondition(!fm.fileExists(atPath: reg.config(.codex).path))
    }

    // A known Agent Island app in an unstable location (e.g. Downloads) is reported as damaged
    // with an actionable move hint instead of an unknown-location conflict.
    let oldDownloads = try makeApp(root + "/Downloads/Agent Island Old.app", helper: "#!/bin/sh\n# old\n")
    try fm.removeItem(atPath: probe.link.path)
    let oldDownloadsTarget = (Registry.canonicalPath(oldDownloads.path) ?? oldDownloads.path) + Probe.helperSuffix
    try fm.createSymbolicLink(atPath: probe.link.path, withDestinationPath: oldDownloadsTarget)
    if case .damaged(let message) = probe.inspect(app: app) {
        precondition(message.contains("非稳定位置"))
    } else { fatalError("unstable app link should be reported as damaged") }

    // A valid managed helper at another stable app path is accepted as compatible.
    let legacy = try makeApp(root + "/Applications/Agent Island Legacy.app", helper: "#!/bin/sh\n# legacy\n")
    try fm.removeItem(atPath: probe.link.path)
    let legacyTarget = (Registry.canonicalPath(legacy.path) ?? legacy.path) + Probe.helperSuffix
    try fm.createSymbolicLink(atPath: probe.link.path, withDestinationPath: legacyTarget)
    check(probe.inspect(app: app), .ready)
    check(probe.removeIfOwned(app: app), false)
    check(try fm.destinationOfSymbolicLink(atPath: probe.link.path), legacyTarget)

    // Failed host config write rolls back a newly created probe and leaves invalid config untouched.
    try fm.removeItem(atPath: probe.link.path)
    try fm.createDirectory(atPath: root + "/.codex", withIntermediateDirectories: true)
    let bad = Data("broken".utf8)
    let codex = reg.config(.codex)
    try bad.write(to: codex)
    do { try reg.attach(.codex, appURL: app); fatalError("invalid config accepted") } catch {}
    check(try Data(contentsOf: codex), bad)
    precondition(!fm.fileExists(atPath: probe.link.path))

    // Symlinked state directory is refused without touching its external target.
    let linkedRoot = home + "/probe-linked-root"
    try fm.createDirectory(atPath: linkedRoot, withIntermediateDirectories: true)
    let linkedApp = try makeApp(linkedRoot + "/Applications/Agent Island.app", helper: "#!/bin/sh\n")
    let external = home + "/probe-external"
    try fm.createDirectory(atPath: external, withIntermediateDirectories: true)
    try fm.createSymbolicLink(atPath: linkedRoot + "/.notch-island", withDestinationPath: external)
    let linkedProbe = Probe(root: linkedRoot)
    if case .conflict = linkedProbe.inspect(app: linkedApp) {} else { fatalError("symlinked state dir accepted") }
    do { try linkedProbe.ensure(app: linkedApp); fatalError("symlinked state dir written") } catch {}
    precondition(!fm.fileExists(atPath: external + "/bin/notch-island-hook"))
}
try testProbeAndAttach()

func testSetup() throws {
    requireTempHome()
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
        if PluginHost(agent: agent) != nil {
            do { try reg.change(agent, remove: false); fatalError("plugin host accepted direct config write") } catch {}
            do { try reg.attach(agent, appURL: URL(fileURLWithPath: home + "/Applications/Agent Island.app")); fatalError("plugin host accepted attach") } catch {}
            continue
        }
        let original = Data("{\"other\":1,\"hooks\":{\"Stop\":[{\"command\":\"keep\"}]}}\n".utf8)
        let verbatim = agent == .opencode || agent == .pi
        if !verbatim { try write(file, original) }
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
        if agent == .codex {
            let obj = try JSONSerialization.jsonObject(with: first) as! Registry.JSON
            let hooks = obj["hooks"] as! [String: [Registry.JSON]]
            check(hooks["Interrupt"]?.count, 1)
            precondition((hooks["Interrupt"]?.first?["hooks"] as? [Registry.JSON])?.first?["command"] as? String != nil)
        }
        if agent == .copilot {
            let obj = try JSONSerialization.jsonObject(with: first) as! Registry.JSON
            let hooks = obj["hooks"] as! [String: [Registry.JSON]]
            check(hooks["Notification"]?.count, nil)
            check(hooks["permissionRequest"]?.count, 1)
            check(hooks["errorOccurred"]?.count, 1)
            check(hooks["userPromptSubmitted"]?.count, 1)
            precondition((hooks["notification"]?.first?["bash"] as? String)?.contains("--event notification ") == true)
        }
        if !verbatim {
            check(try Data(contentsOf: URL(fileURLWithPath: file.path + ".bak-agent-island")), original)
            precondition(String(decoding: first, as: UTF8.self).contains("keep"))
        }
        if agent == .claude {
            var obj = try JSONSerialization.jsonObject(with: first) as! Registry.JSON
            var hooks = obj["hooks"] as! [String: [Registry.JSON]]
            check(hooks["PostToolUseFailure"]?.count, 1)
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
        if verbatim { precondition(!fm.fileExists(atPath: file.path)) }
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
    try fm.removeItem(at: reg.config(.codex))
    // Existing backup files are never overwritten.
    let cursorFile = reg.config(.cursor)
    let cursorBackup = URL(fileURLWithPath: cursorFile.path + ".bak-agent-island")
    let sentinel = Data("user-backup-sentinel\n".utf8)
    try sentinel.write(to: cursorBackup)
    try reg.change(.cursor, remove: false)
    check(try Data(contentsOf: cursorBackup), sentinel)
    try reg.change(.cursor, remove: true)
    check(try Data(contentsOf: cursorBackup), sentinel)
    // A legacy Pi extension without a receipt is never overwritten; the hint must be
    // actionable without telling the user to disconnect a non-existent receipt.
    let piFile = reg.config(.pi), piReceipt = reg.receipt(.pi)
    let oldPi = Data("// old agent-island extension notch-island-hook\n".utf8)
    try write(piFile, oldPi)
    do { try reg.change(.pi, remove: false); fatalError("legacy Pi extension overwritten") } catch {
        let message = error.localizedDescription
        precondition(message.contains("备份") && message.contains("手动移走") && message.contains("connect pi"))
        precondition(!message.contains("disconnect pi"))
    }
    check(try Data(contentsOf: piFile), oldPi)
    // Follow the hint: back up and move the old file, then connect installs the bundled version.
    let legacyBackup = URL(fileURLWithPath: piFile.path + ".user-bak")
    try fm.copyItem(atPath: piFile.path, toPath: legacyBackup.path)
    try fm.removeItem(atPath: piFile.path)
    try reg.change(.pi, remove: false)
    check(reg.connected(.pi), true)
    check(try Data(contentsOf: legacyBackup), oldPi)
    try reg.change(.pi, remove: true)
    check(try Data(contentsOf: legacyBackup), oldPi)
    // Simulate a managed stale receipt whose installed hash matches the old file.
    try write(piFile, oldPi)
    let oldHash = Data(SHA256.hash(data: oldPi)).base64EncodedString()
    try write(piReceipt, Data("{\"installed\":\"\(oldHash)\"}\n".utf8))
    do { try reg.change(.pi, remove: false); fatalError("stale managed Pi overwritten") } catch {
        precondition(error.localizedDescription.contains("disconnect pi") && error.localizedDescription.contains("connect pi"))
    }
    check(try Data(contentsOf: piFile), oldPi)
    check(reg.piUpgradePending(), true)
    // Explicit disconnect removes only the old owned file; reconnect installs the bundled version.
    try reg.change(.pi, remove: true)
    precondition(!fm.fileExists(atPath: piFile.path))
    try reg.change(.pi, remove: false)
    check(reg.connected(.pi), true)
    check(reg.piUpgradePending(), false)
    // A manually edited Pi extension is preserved by both connect and disconnect, and the
    // error explains how to back up/move it (plus clear the old receipt) before reconnecting.
    let manualPi = Data("// user edit agent-island notch-island-hook\n".utf8)
    try write(piFile, manualPi)
    do { try reg.change(.pi, remove: false); fatalError("manual Pi overwritten") } catch {
        let message = error.localizedDescription
        precondition(message.contains("手动修改") && message.contains("备份") && message.contains("手动移走"))
        precondition(message.contains("disconnect pi") && message.contains("connect pi"))
        precondition(!message.contains("先断开再重新接入"))
    }
    check(try Data(contentsOf: piFile), manualPi)
    do { try reg.change(.pi, remove: true); fatalError("manual Pi removed") } catch {
        let message = error.localizedDescription
        precondition(message.contains("手动修改") && message.contains("备份") && message.contains("手动移走"))
    }
    check(try Data(contentsOf: piFile), manualPi)
    // Follow the hint: back up/move the file, clear the stale receipt, then reconnect.
    let manualBackup = URL(fileURLWithPath: piFile.path + ".manual-bak")
    try fm.copyItem(atPath: piFile.path, toPath: manualBackup.path)
    try fm.removeItem(atPath: piFile.path)
    try reg.change(.pi, remove: true)
    precondition(!fm.fileExists(atPath: piReceipt.path))
    try reg.change(.pi, remove: false)
    check(reg.connected(.pi), true)
    check(try Data(contentsOf: manualBackup), manualPi)
    try reg.change(.pi, remove: true)
    check(try Data(contentsOf: manualBackup), manualPi)
    // Recovery eligibility excludes unconnected and ignored hosts, and stale async results
    // are dropped if the host disconnects or is ignored during the scan.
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
    // A snapshot enabled set captured before a disconnect cannot apply afterward.
    var stale = Event(agent: .claude, id: "stale", event: .working)
    stale.host_app = "Terminal"; stale.pid = getpid()
    let enabledAtScan: Set<Agent> = [.claude]
    let liveAfterDisconnect = Recovery.eligibleAgents(registry: reg, prefs: prefs)
    check(Recovery.shouldRecover(stale, enabled: enabledAtScan, hosts: [:]), true)
    check(Recovery.shouldRecover(stale, enabled: liveAfterDisconnect, hosts: [:]), false)
    var agy = Event(agent: .antigravity, id: "agy", event: .working)
    agy.host_app = "com.google.antigravity"; agy.pid = getpid()
    check(Recovery.shouldRecover(agy, enabled: [.antigravity], hosts: ["com.google.antigravity": getpid()]), true)
    check(Recovery.shouldRecover(agy, enabled: [.antigravity], hosts: ["com.google.antigravity": getpid() + 1]), false)
    check(Recovery.shouldRecover(agy, enabled: [], hosts: ["com.google.antigravity": getpid()]), false)
    let formatter = DateFormatter(); formatter.dateFormat = "yyyy/MM/dd"
    let today = formatter.string(from: Date())
    let codexDir = home + "/.codex/sessions/\(today)/"
    try fm.createDirectory(atPath: codexDir, withIntermediateDirectories: true)
    // Same-directory unrelated processes must not anchor a Codex rollout.
    let decoy = Process()
    decoy.executableURL = URL(fileURLWithPath: "/bin/sleep")
    decoy.arguments = ["60"]
    decoy.currentDirectoryURL = URL(fileURLWithPath: home)
    try decoy.run()
    defer { decoy.terminate() }
    usleep(100_000)
    let activeCodex = UUID().uuidString
    try write(URL(fileURLWithPath: codexDir + "rollout-active-\(activeCodex).jsonl"),
              Data("{\"type\":\"session_meta\",\"payload\":{\"cwd\":\"\(home)\"}}\n{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}\n".utf8))
    try write(URL(fileURLWithPath: codexDir + "rollout-done-\(UUID()).jsonl"),
              Data("{\"type\":\"session_meta\",\"payload\":{\"cwd\":\"\(home)\"}}\n{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}\n{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\"}}\n".utf8))
    let claude = home + "/.claude/sessions/", brain = home + "/.gemini/antigravity/brain/"
    let transcript = "/.system_generated/logs/transcript.jsonl"
    let active = Data("{\"type\":\"USER_INPUT\"}\n".utf8)
    for i in 0..<260 {
        let file = claude + "old-\(i).json", dir = brain + "old-\(i)"
        try write(URL(fileURLWithPath: file), Data("{}".utf8))
        try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for path in [file, dir] {
            try fm.setAttributes([.modificationDate: Date().addingTimeInterval(i < 130 ? -3600 : -600)], ofItemAtPath: path)
        }
    }
    try write(URL(fileURLWithPath: claude + "z.json"), Data("{\"sessionId\":\"test\",\"pid\":\(getpid()),\"status\":\"busy\"}".utf8))
    try write(URL(fileURLWithPath: brain + "z" + transcript), active)
    try write(URL(fileURLWithPath: home + "/.gemini/antigravity-ide/brain/ide" + transcript), active)
    // A subagent transcript must not recover as a separate card even when fresh.
    // Use a fresh non-WAL summary DB so the read-only immutable query sees the row.
    try write(URL(fileURLWithPath: brain + "sub" + transcript), active)
    let summaryPath = home + "/.gemini/antigravity/conversation_summaries.db"
    try? fm.removeItem(atPath: summaryPath)
    for suffix in ["-wal", "-shm"] { try? fm.removeItem(atPath: summaryPath + suffix) }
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
        Recovery.snapshot(root: home, timeout: 1800, hosts: hosts, agents: agents).map { $0.0 }
    }
    // A same-directory sleep is not Codex; no card is recovered until a trusted codex process exists.
    check(snapshot([:], agents: [.codex]).count, 0)
    let running = try launchFakeCodex(root: home)
    usleep(100_000)
    defer { running.terminate() }
    // Recover only a Codex transcript anchored to a live trusted process cwd; ghost logs stay retired.
    let recoveredAgents = Set(snapshot([:]).map(\.agent))
    check(recoveredAgents.contains(.codex), true)
    let codexCard = snapshot([:]).first { $0.agent == .codex }
    precondition(codexCard != nil)
    check(codexCard!.session_id, activeCodex)
    check(codexCard!.pid, running.processIdentifier)
    check(codexCard!.workspace, home)
    // History is not read for disabled hosts.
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
        let root = home + "/" + name
        let path = root + "/.gemini/antigravity/brain/agy" + transcript
        try write(URL(fileURLWithPath: path), Data((lines.joined(separator: "\n") + "\n").utf8))
        return Recovery.snapshot(root: root, timeout: 1800, hosts: [desktop: getpid()], agents: [.antigravity]).map { $0.0 }
            .filter { $0.agent == .antigravity && $0.session_id == "agy" }
    }
    // A completed Antigravity turn (DONE with no tool calls) is not an active round.
    check(try agyRoot("recovery-done", [
        "{\"type\":\"USER_INPUT\"}",
        "{\"type\":\"PLANNER_RESPONSE\",\"status\":\"DONE\"}"
    ]).count, 0)
    check(try agyRoot("recovery-done-empty", [
        "{\"type\":\"USER_INPUT\"}",
        "{\"type\":\"PLANNER_RESPONSE\",\"status\":\"DONE\",\"tool_calls\":[]}"
    ]).count, 0)
    // A tool-running turn has non-empty tool_calls and must recover as working.
    let toolRound = try agyRoot("recovery-tools", [
        "{\"type\":\"USER_INPUT\"}",
        "{\"type\":\"PLANNER_RESPONSE\",\"status\":\"DONE\",\"tool_calls\":[{\"name\":\"run_command\"}]}",
        "{\"type\":\"GENERIC\"}"
    ])
    check(toolRound.count, 1); check(toolRound[0].event, .working)
    // A streaming PLANNER_RESPONSE (RUNNING, no tool calls yet) is still active.
    let streaming = try agyRoot("recovery-streaming", [
        "{\"type\":\"PLANNER_RESPONSE\",\"status\":\"RUNNING\"}"
    ])
    check(streaming.count, 1); check(streaming[0].event, .working)
}
try testSetup()

func testCodexRecovery() throws {
    requireTempHome()
    let fm = FileManager.default
    let root = home + "/codex-recovery"
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyy/MM/dd"
    let dir = root + "/.codex/sessions/" + formatter.string(from: Date()) + "/"
    try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    func write(_ name: String, _ lines: [String]) throws -> String {
        let path = dir + name
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: URL(fileURLWithPath: path))
        return path
    }
    let decoy = Process()
    decoy.executableURL = URL(fileURLWithPath: "/bin/sleep")
    decoy.arguments = ["60"]
    decoy.currentDirectoryURL = URL(fileURLWithPath: root)
    try decoy.run()
    defer { decoy.terminate() }
    // Real Codex rollouts keep session metadata and task_started near the start, then append
    // far more than 64 KiB of activity. Recovery must find the active turn without reading
    // unbounded history, and anchor it through the session_meta cwd (task_started has no cwd).
    let big = String(repeating: "x", count: 140000)
    let active = UUID().uuidString
    _ = try write("rollout-active-\(active).jsonl", [
        "{\"type\":\"session_meta\",\"payload\":{\"id\":\"\(active)\",\"cwd\":\"\(root)\"}}",
        "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}",
        "{\"type\":\"response_item\",\"payload\":{\"type\":\"custom_tool_call_output\",\"output\":\"\(big)\"}}",
        "{\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\"}}"
    ])
    let done = UUID().uuidString
    _ = try write("rollout-done-\(done).jsonl", [
        "{\"type\":\"session_meta\",\"payload\":{\"id\":\"\(done)\",\"cwd\":\"\(root)\"}}",
        "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}",
        "{\"type\":\"response_item\",\"payload\":{\"type\":\"custom_tool_call_output\",\"output\":\"\(big)\"}}",
        "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_complete\"}}"
    ])
    // An active rollout whose recorded cwd has no live process must stay retired.
    let ghost = UUID().uuidString
    _ = try write("rollout-ghost-\(ghost).jsonl", [
        "{\"type\":\"session_meta\",\"payload\":{\"id\":\"\(ghost)\",\"cwd\":\"\(root)/missing\"}}",
        "{\"type\":\"event_msg\",\"payload\":{\"type\":\"task_started\"}}",
        "{\"type\":\"response_item\",\"payload\":{\"type\":\"custom_tool_call_output\",\"output\":\"\(big)\"}}"
    ])
    usleep(100_000)
    // Only the unrelated sleep shares the cwd: no Codex recovery.
    check(Recovery.snapshot(root: root, timeout: 1800, hosts: [:], agents: [.codex]).isEmpty, true)
    // A real codex executable restores the active rollout; disabled hosts are not read.
    let running = try launchFakeCodex(root: root)
    usleep(100_000)
    defer { running.terminate() }
    check(Recovery.snapshot(root: root, timeout: 1800, hosts: [:], agents: [.claude]).isEmpty, true)
    let events = Recovery.snapshot(root: root, timeout: 1800, hosts: [:], agents: [.codex]).map { $0.0 }
    let recovered = events.filter { $0.agent == .codex }
    check(recovered.count, 1)
    check(recovered[0].session_id, active)
    check(recovered[0].workspace, root)
    check(recovered[0].pid, running.processIdentifier)
    check(recovered[0].event, .working)
}
try testCodexRecovery()

func testDSHPlugin() throws {
    requireTempHome()
    let fm = FileManager.default
    let root = home + "/dsh-plugin-root"
    let repo = URL(fileURLWithPath: fm.currentDirectoryPath)
    func makeApp(_ base: String) throws -> (URL, URL) {
        let app = URL(fileURLWithPath: base + "/Applications/Agent Island.app")
        try fm.createDirectory(atPath: app.path + "/Contents/Helpers", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: app.path + "/Contents/Resources/integrations", withIntermediateDirectories: true)
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>CFBundleIdentifier</key><string>local.agent-island</string></dict></plist>
        """
        try Data(plist.utf8).write(to: URL(fileURLWithPath: app.path + "/Contents/Info.plist"))
        let helper = app.path + Probe.helperSuffix
        try Data("#!/bin/sh\n".utf8).write(to: URL(fileURLWithPath: helper))
        precondition(chmod(helper, 0o755) == 0)
        let resources = app.appendingPathComponent("Contents/Resources")
        try fm.copyItem(at: repo.appendingPathComponent("integrations/dsh-agent-island"),
                        to: resources.appendingPathComponent("integrations/dsh-agent-island"))
        return (app, resources)
    }
    let (app, resources) = try makeApp(root)
    let integrity = try DSHPlugin.validateBundled(resources: resources)
    check(integrity.manifest.name, "dsh-agent-island")
    check(integrity.manifest.version, "1.0.0")
    check(integrity.manifest.enginesDSH, DSHPlugin.supportedEngines)
    check(integrity.files, DSHPlugin.requiredFiles)
    precondition(integrity.digest.count == 64)
    _ = try DSHPlugin.stableBundled(root: root, resources: resources, appURL: app)
    // Unstable location is rejected.
    let (unstableApp, unstableResources) = try makeApp(root + "/Downloads")
    do {
        _ = try DSHPlugin.stableBundled(root: root, resources: unstableResources, appURL: unstableApp)
        fatalError("unstable app accepted")
    } catch {
        precondition(error.localizedDescription.contains("应用程序") || error.localizedDescription.contains("稳定"))
    }
    // Missing bundled file is rejected as incomplete.
    let (brokenApp, brokenResources) = try makeApp(root + "/Broken")
    try fm.removeItem(at: brokenResources.appendingPathComponent("integrations/dsh-agent-island/index.js"))
    do {
        _ = try DSHPlugin.stableBundled(root: root, resources: brokenResources, appURL: brokenApp)
        fatalError("incomplete plugin accepted")
    } catch {
        precondition(error.localizedDescription.contains("DSH 插件"))
    }
    // Plan states: not installed, fresh, existing/update/current.
    let registry = Registry(root: root, resources: resources)
    let notInstalled = try DSHPlugin.plan(root: root, resources: resources, appURL: app)
    check(notInstalled.state, .notInstalled)
    precondition(notInstalled.installSteps.contains("未备份") && notInstalled.installSteps.contains("未安装插件"))
    precondition(!notInstalled.stateDescription.contains("成功"))
    try fm.createDirectory(atPath: root + "/.dsh/profiles/desktop", withIntermediateDirectories: true)
    let fresh = try DSHPlugin.plan(root: root, resources: resources, appURL: app)
    check(fresh.state, .fresh(version: "1.0.0"))
    precondition(fresh.installSteps.contains("本地目录") && fresh.installSteps.contains("重启 DSH"))
    precondition(fresh.installSteps.contains("不算安装完成"))
    let profile = root + "/.dsh/profiles/desktop"
    let config = profile + "/package.json"
    let original = Data("{\"dependencies\":{\"dsh-agent-island\":\"0.9.0\"},\"keep\":true}\n".utf8)
    try original.write(to: URL(fileURLWithPath: config))
    let sentinel = Data("user-backup-sentinel\n".utf8)
    try sentinel.write(to: URL(fileURLWithPath: config + ".bak-agent-island"))
    try Data("patch: keep\n".utf8).write(to: URL(fileURLWithPath: profile + "/cordis.patch.yml"))
    let backup = try registry.backupDSH()
    check(try Data(contentsOf: URL(fileURLWithPath: config + ".bak-agent-island")), sentinel)
    check(try Data(contentsOf: URL(fileURLWithPath: config)), original)
    check(backup.backupPaths.count, 2)
    check(backup.createdPaths.count, 2)
    precondition(backup.summary.contains("新建备份"))
    let existing = try DSHPlugin.plan(root: root, resources: resources, appURL: app)
    check(existing.state, .existing(spec: "0.9.0", installedVersion: nil))
    precondition(existing.stateDescription.contains("已有 dsh-agent-island"))
    precondition(existing.installSteps.contains("更新步骤") && existing.installSteps.contains("不算更新完成"))
    let modules = profile + "/node_modules/dsh-agent-island"
    try fm.createDirectory(atPath: modules, withIntermediateDirectories: true)
    try Data("{\"name\":\"dsh-agent-island\",\"version\":\"0.9.0\"}\n".utf8).write(to: URL(fileURLWithPath: modules + "/package.json"))
    let old = try DSHPlugin.plan(root: root, resources: resources, appURL: app)
    check(old.state, .existing(spec: "0.9.0", installedVersion: "0.9.0"))
    precondition(old.stateDescription.contains("需要更新"))
    try Data("{\"name\":\"dsh-agent-island\",\"version\":\"1.0.0\"}\n".utf8).write(to: URL(fileURLWithPath: modules + "/package.json"))
    let current = try DSHPlugin.plan(root: root, resources: resources, appURL: app)
    check(current.state, .existing(spec: "0.9.0", installedVersion: "1.0.0"))
    precondition(current.stateDescription.contains("与随包版本一致") && current.stateDescription.contains("仍需在 DSH 插件管理器中确认"))
    // DSH app detection without profile marks fresh rather than not installed.
    let appOnlyRoot = home + "/dsh-app-only"
    let (appOnlyApp, appOnlyResources) = try makeApp(appOnlyRoot)
    let appOnly = try DSHPlugin.plan(root: appOnlyRoot, resources: appOnlyResources, appURL: appOnlyApp,
                                     dshAppURL: URL(fileURLWithPath: "/Applications/DSH.app"))
    check(appOnly.state, .fresh(version: "1.0.0"))
    // Invalid config is refused before any backup is attempted.
    let invalidRoot = home + "/dsh-invalid"
    let (invalidApp, invalidResources) = try makeApp(invalidRoot)
    try fm.createDirectory(atPath: invalidRoot + "/.dsh/profiles/desktop", withIntermediateDirectories: true)
    try Data("broken".utf8).write(to: URL(fileURLWithPath: invalidRoot + "/.dsh/profiles/desktop/package.json"))
    do {
        _ = try DSHPlugin.plan(root: invalidRoot, resources: invalidResources, appURL: invalidApp)
        fatalError("invalid DSH config accepted")
    } catch {
        precondition(error.localizedDescription.contains("不是 JSON"))
    }
    precondition(!fm.fileExists(atPath: invalidRoot + "/.dsh/profiles/desktop/package.json.bak-agent-island"))
    // Damaged bundled plugin prevents backupDSH from writing any backup.
    let damagedRoot = home + "/dsh-damaged"
    try fm.createDirectory(atPath: damagedRoot + "/.dsh/profiles/desktop", withIntermediateDirectories: true)
    try Data("{\"dependencies\":{}}\n".utf8).write(to: URL(fileURLWithPath: damagedRoot + "/.dsh/profiles/desktop/package.json"))
    let damagedRegistry = Registry(root: damagedRoot, resources: brokenResources)
    do {
        _ = try damagedRegistry.backupDSH()
        fatalError("damaged plugin backup accepted")
    } catch {
        precondition(error.localizedDescription.contains("DSH 插件"))
    }
    precondition(!fm.fileExists(atPath: damagedRoot + "/.dsh/profiles/desktop/package.json.bak-agent-island"))
}
try testDSHPlugin()

func testPluginIntegrations() throws {
    requireTempHome()
    let fm = FileManager.default
    let repo = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let root = home + "/plugin-root"
    let app = root + "/Applications/Agent Island.app"
    let resources = URL(fileURLWithPath: app + "/Contents/Resources")
    let appURL = URL(fileURLWithPath: app)
    func write(_ path: String, _ text: String, executable: Bool = false) throws {
        try fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: URL(fileURLWithPath: path))
        if executable { chmod(path, 0o755) }
    }
    try write(app + "/Contents/Info.plist", """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict><key>CFBundleIdentifier</key><string>local.agent-island</string></dict></plist>
    """)
    try write(app + "/Contents/Helpers/notch-island-hook", "#!/bin/sh\nexit 0\n", executable: true)
    for host in PluginHost.allCases {
        let dest = app + "/Contents/Resources/integrations/" + host.integrationDirectory
        try fm.createDirectory(atPath: (dest as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try fm.copyItem(atPath: repo.appendingPathComponent("integrations/" + host.integrationDirectory).path, toPath: dest)
    }
    let reg = Registry(root: root, resources: resources)
    for host in PluginHost.allCases {
        let integrity = try PluginIntegration.validateBundled(resources: resources, host: host)
        check(integrity.name, "agent-island")
        check(integrity.version, "1.0.0")
        check(integrity.files, host.requiredFiles)
        precondition(!integrity.digest.isEmpty && integrity.hookCommand == host.expectedHookCommand)
        check(integrity.events, host.events)
        let notInstalled = try PluginIntegration.plan(root: root, resources: resources, appURL: appURL, host: host)
        if case .notInstalled = notInstalled.state {} else { fatalError("\(host) should be not installed") }
        precondition(notInstalled.stateDescription.contains("未检测到"))
        precondition(notInstalled.preview.contains("--agent \(host.agent.rawValue)"))
        do { _ = try PluginIntegration.export(root: root, resources: resources, appURL: appURL, host: host); fatalError("exported without host app") } catch {}
        precondition(!fm.fileExists(atPath: PluginIntegration.exportDirectory(root: root, host: host)))
        check(reg.installed(host.agent), false)
    }
    // Fake host app bundles in the isolated HOME.
    for name in ["DoubaoWork", "WorkBuddy"] {
        try write(root + "/Applications/" + name + ".app/Contents/Info.plist", "<plist><dict/></plist>")
    }
    check(reg.installed(.doubao), true)
    check(reg.installed(.workbuddy), true)
    check(reg.connected(.doubao), false)
    check(reg.connected(.workbuddy), false)
    do { try reg.change(.doubao, remove: false); fatalError("doubao direct config write accepted") } catch {}
    do { try reg.attach(.workbuddy, appURL: appURL); fatalError("workbuddy attach accepted") } catch {}
    for host in PluginHost.allCases {
        let fresh = try PluginIntegration.plan(root: root, resources: resources, appURL: appURL, host: host)
        if case .fresh(let version) = fresh.state { check(version, "1.0.0") } else { fatalError("\(host) should be fresh") }
        let result = try PluginIntegration.export(root: root, resources: resources, appURL: appURL, host: host)
        check(result.version, "1.0.0")
        precondition(fm.fileExists(atPath: result.pluginPath) && fm.fileExists(atPath: result.zipPath))
        let pluginHooks = host == .doubao ? host.hooksRelativePath : "hooks/hooks.json"
        precondition(fm.fileExists(atPath: result.pluginPath + "/" + pluginHooks))
        precondition(result.preview.contains(host.events.first!) && result.preview.contains(host.expectedHookCommand))
        precondition(result.steps.contains("不算接入完成") || result.steps.contains("不代表"))
        let zipData = try Data(contentsOf: URL(fileURLWithPath: result.zipPath))
        precondition(!result.zipPath.isEmpty && !zipData.isEmpty)
        let exported = try PluginIntegration.plan(root: root, resources: resources, appURL: appURL, host: host)
        if case .existing(_, let matches) = exported.state { check(matches, true) } else { fatalError("\(host) should be exported") }
        precondition(exported.stateDescription.contains("不代表已接入"))
        // Modify the export, re-export and verify the old export is backed up, not overwritten.
        let exportRootDir = result.marketplacePath ?? result.pluginPath
        let readme = exportRootDir + "/" + host.readmeRelativePath
        let tampered = Data("tampered-\(host.rawValue)".utf8)
        try tampered.write(to: URL(fileURLWithPath: readme))
        let dirty = try PluginIntegration.plan(root: root, resources: resources, appURL: appURL, host: host)
        if case .existing(_, let matches) = dirty.state { check(matches, false) } else { fatalError("\(host) dirty export not detected") }
        let second = try PluginIntegration.export(root: root, resources: resources, appURL: appURL, host: host)
        check(second.backupPaths.count, 2)
        let backupDir = second.backupPaths.first { !$0.hasSuffix(".zip.bak-agent-island") }!
        check(try Data(contentsOf: URL(fileURLWithPath: backupDir + "/" + host.readmeRelativePath)), tampered)
        check(try Data(contentsOf: URL(fileURLWithPath: readme)) != tampered, true)
        check(PluginIntegration.hasExport(root: root, host: host), true)
        check(reg.hasAnyConnection(), true)
        let removed = try PluginIntegration.removeExport(root: root, host: host)
        check(removed.count, 2)
        precondition(fm.fileExists(atPath: backupDir))
        check(PluginIntegration.hasExport(root: root, host: host), false)
        let afterRemove = try PluginIntegration.plan(root: root, resources: resources, appURL: appURL, host: host)
        if case .fresh = afterRemove.state {} else { fatalError("\(host) export not removed") }
    }
    // The plugin scripts depend on the native probe; exporting keeps it required, and
    // the export path rejects a symlinked state directory before any read/write/delete.
    let probe = Probe(root: root)
    check(try probe.ensure(app: appURL), true)
    if case .ready = probe.inspect(app: appURL) {} else { fatalError("probe not ready") }
    _ = try PluginIntegration.export(root: root, resources: resources, appURL: appURL, host: .doubao)
    check(reg.hasAnyConnection(), true)
    _ = try PluginIntegration.removeExport(root: root, host: .doubao)
    check(reg.hasAnyConnection(), false)
    let linkedRoot = root + "/linked-state-root"
    let external = root + "/linked-state-external"
    try fm.createDirectory(atPath: linkedRoot, withIntermediateDirectories: true)
    try fm.createDirectory(atPath: external + "/export/doubao/doubao-agent-island", withIntermediateDirectories: true)
    let sentinel = external + "/export/doubao/doubao-agent-island/README.md"
    try Data("sentinel".utf8).write(to: URL(fileURLWithPath: sentinel))
    try fm.createSymbolicLink(atPath: linkedRoot + "/.notch-island", withDestinationPath: external)
    do { _ = try PluginIntegration.removeExport(root: linkedRoot, host: .doubao); fatalError("symlinked state dir removed") } catch {}
    check(try Data(contentsOf: URL(fileURLWithPath: sentinel)), Data("sentinel".utf8))
    check(PluginIntegration.hasExport(root: linkedRoot, host: .doubao), false)
    do { _ = try PluginIntegration.plan(root: linkedRoot, resources: resources, appURL: appURL, host: .doubao); fatalError("symlinked state dir accepted") } catch {}
    // Damaged bundled plugin is rejected before any export/backup.
    let broken = root + "/Applications/Broken Island.app"
    try fm.copyItem(atPath: app, toPath: broken)
    try fm.removeItem(atPath: broken + "/Contents/Resources/integrations/doubao-agent-island/com.doubao/hooks/hooks.json")
    do { _ = try PluginIntegration.validateBundled(resources: URL(fileURLWithPath: broken + "/Contents/Resources"), host: .doubao); fatalError("damaged plugin accepted") } catch {}
    // Non-stable app location is rejected.
    let unstable = root + "/Downloads/Agent Island.app"
    try fm.createDirectory(atPath: root + "/Downloads", withIntermediateDirectories: true)
    try fm.copyItem(atPath: app, toPath: unstable)
    do { _ = try PluginIntegration.stableBundled(root: root, resources: URL(fileURLWithPath: unstable + "/Contents/Resources"), appURL: URL(fileURLWithPath: unstable), host: .doubao); fatalError("unstable app accepted") } catch {}
    // A tampered hook command is rejected.
    let tamperedResources = root + "/Tampered/Contents/Resources"
    try fm.createDirectory(atPath: root + "/Tampered", withIntermediateDirectories: true)
    try fm.copyItem(atPath: app + "/Contents", toPath: root + "/Tampered/Contents")
    let hooksPath = tamperedResources + "/integrations/workbuddy-agent-island/plugins/agent-island/hooks/hooks.json"
    let tamperedHooks = try String(contentsOfFile: hooksPath, encoding: .utf8).replacingOccurrences(of: "${CODEBUDDY_PLUGIN_ROOT}", with: "${PLUGIN_ROOT}")
    try Data(tamperedHooks.utf8).write(to: URL(fileURLWithPath: hooksPath))
    do { _ = try PluginIntegration.validateBundled(resources: URL(fileURLWithPath: tamperedResources), host: .workbuddy); fatalError("tampered hook accepted") } catch {}
}
try testPluginIntegrations()
print("Store tests passed")
