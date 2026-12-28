import Foundation
import SQLite3
import Shared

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
    let closed = home + "/closed"
    let dir = closed + "/.gemini/antigravity"
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    try FileManager.default.copyItem(atPath: path, toPath: dir + "/conversation_summaries.db")
    check(AntigravityInfo.lookup(row, root: closed), info)
    check(try FileManager.default.contentsOfDirectory(atPath: dir), ["conversation_summaries.db"])
}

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
    check(store.sessions["codex:alpha"]?.chatTitle, nil)
    check(rowA.project, "Project A")
    check(rowA.detail, "")
    store.apply(event("not-in-db", .working, workspace: "/tmp/Project D"))
    check(lookup(store.sessions["codex:not-in-db"]!), nil)
    store.apply(event("prompt-only", .working, workspace: "/tmp/Project C"))
    let rowC = store.sessions["codex:prompt-only"]!
    let infoC = lookup(rowC)
    check(infoC, CodexInfo(name: nil))
    check(rowC.chatTitle, nil)
    store.updateCodexInfo(infoC, for: rowC)
    check(store.sessions["codex:prompt-only"]?.chatTitle, nil)
    var withTool = event("prompt-only", .tool_start, workspace: "/tmp/Project C")
    withTool.tool = "bash"; withTool.summary = "思考中"
    store.apply(withTool)
    check(store.sessions["codex:prompt-only"]?.detail, "bash · 思考中")
    check(lookup(rowA)?.name, "已命名会话甲")
    check(lookup(rowB)?.name, "会话乙")
    store.updateCodexInfo(lookup(rowA)!, for: rowA)
    store.updateCodexInfo(lookup(rowB)!, for: rowB)
    check(store.sessions["codex:alpha"]?.chatTitle, "已命名会话甲")
    check(store.sessions["codex:beta"]?.chatTitle, "会话乙")
    check(store.sessions["codex:alpha"]?.project, "Project A")
    check(store.sessions["codex:beta"]?.project, "Project B")
    check(store.sessions["codex:alpha"]?.detail, "已命名会话甲")
    check(store.ordered.map(\.status), [.pending, .running, .running, .running])
    check(store.ordered.first?.chatTitle, "会话乙")
    var newer = event("alpha", .tool_start, workspace: "file:///tmp/Project%20A")
    newer.tool = "swift"; newer.ts = (rowA.timestamp ?? 0) + 1000
    store.apply(newer, now: rowA.updated.addingTimeInterval(1))
    let currentA = store.sessions["codex:alpha"]!
    check(currentA.updated > rowA.updated, true)
    store.updateCodexInfo(CodexInfo(name: "过期回填"), for: rowA)
    check(store.sessions["codex:alpha"]?.chatTitle, "已命名会话甲")
    try makeDB(dir + "/state_4.sqlite", "INSERT INTO threads VALUES ('alpha', '旧版名称', '旧提示词');")
    check(lookup(currentA)?.name, "已命名会话甲")
    var db: OpaquePointer?
    check(sqlite3_open(path, &db), SQLITE_OK)
    check(sqlite3_exec(db, "UPDATE threads SET name = '会话甲改名' WHERE id = 'alpha';", nil, nil, nil), SQLITE_OK)
    check(sqlite3_close(db), SQLITE_OK)
    let renamed = lookup(store.sessions["codex:alpha"]!)!
    check(renamed.name, "会话甲改名")
    store.updateCodexInfo(renamed, for: store.sessions["codex:alpha"]!)
    check(store.sessions["codex:alpha"]?.chatTitle, "会话甲改名")
    check(sqlite3_open(path, &db), SQLITE_OK)
    check(sqlite3_exec(db, "UPDATE threads SET name = NULL WHERE id = 'alpha';", nil, nil, nil), SQLITE_OK)
    check(sqlite3_close(db), SQLITE_OK)
    let cleared = lookup(store.sessions["codex:alpha"]!)
    check(cleared, CodexInfo(name: nil))
    store.updateCodexInfo(cleared, for: store.sessions["codex:alpha"]!)
    check(store.sessions["codex:alpha"]?.chatTitle, nil)
    precondition(!(store.sessions["codex:alpha"]?.detail ?? "").contains("会话甲改名"))
    let injected = Session(id: "codex:' OR 1=1 --", agent: .codex, status: .running, since: rowA.since, updated: rowA.updated)
    check(lookup(injected), nil)
    try fm.removeItem(atPath: dir + "/state_4.sqlite")
    try Data("not a database".utf8).write(to: URL(fileURLWithPath: path))
    check(lookup(store.sessions["codex:alpha"]!), nil)
}
