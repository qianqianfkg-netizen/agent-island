import Foundation
import SQLite3
import Shared

// Bounded snapshots only. A recent log alone does not prove activity.
enum Recovery {
    typealias JSON = [String: Any]
    static let supported: Set<Agent> = [.claude, .codex, .antigravity]
    // Recovery only reads history for connected, non-ignored hosts.
    static func eligibleAgents(registry: Registry, prefs: UserDefaults) -> Set<Agent> {
        Set(supported.filter { registry.connected($0) && !prefs.bool(forKey: "ignored." + $0.rawValue) })
    }
    // Re-checked on the main queue before applying an async snapshot so a host that was
    // disconnected or ignored during the scan cannot receive stale backfill.
    static func shouldRecover(_ e: Event, enabled: Set<Agent>, hosts: [String: Int32]) -> Bool {
        guard enabled.contains(e.agent) else { return false }
        if e.agent == .antigravity { return hosts[e.host_app ?? ""] == e.pid }
        return true
    }
    // Antigravity records subagents in conversation_summaries.db with a parent id and
    // nesting_depth > 0. Recovery must not resurrect them as separate island cards.
    private static func isSubagent(root: String, folder: String, id: String) -> Bool {
        let path = root + "/.gemini/" + folder + "/conversation_summaries.db"
        guard FileManager.default.fileExists(atPath: path) else { return false }
        // A read-only SQLite connection can still create WAL sidecars. Use an immutable
        // snapshot only for a checkpointed file; a live WAL must already have its -shm.
        let live = FileManager.default.fileExists(atPath: path + "-wal")
        let fm = FileManager.default
        guard live == fm.fileExists(atPath: path + "-shm"), !fm.fileExists(atPath: path + "-journal") else { return false }
        let uri = URL(fileURLWithPath: path).absoluteString + (live ? "" : "?immutable=1")
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI
        guard sqlite3_open_v2(uri, &db, flags, nil) == SQLITE_OK else { return false }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let sql = "SELECT 1 FROM conversation_summaries WHERE conversation_id = ? AND " +
                  "(nesting_depth > 0 OR parent_conversation_id <> '') LIMIT 1"
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK,
              sqlite3_bind_text(statement, 1, id, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK else { return false }
        return sqlite3_step(statement) == SQLITE_ROW
    }
    static func snapshot(root: String, timeout: TimeInterval, hosts: [String: Int32], agents: Set<Agent>,
                         isCancelled: () -> Bool = { false }) -> [(Event, Date)] {
        let fm = FileManager.default
        var result: [(Event, Date)] = []
        func names(_ path: String) -> [String] {
            ((try? fm.contentsOfDirectory(atPath: path)) ?? []).filter { !$0.hasPrefix(".") }
        }
        func recent(_ path: String, type: FileAttributeType = .typeRegular) -> Date? {
            guard let meta = try? fm.attributesOfItem(atPath: path), meta[.type] as? FileAttributeType == type,
                  let date = meta[.modificationDate] as? Date, date.timeIntervalSinceNow > -timeout else { return nil }
            return date
        }
        func newest(_ dir: String, type: FileAttributeType, suffix: String = "") -> ArraySlice<(String, Date)> {
            let entries = names(dir).compactMap { name -> (String, Date)? in
                guard name.hasSuffix(suffix), let date = recent(dir + name, type: type) else { return nil }
                return (name, date)
            }
            return entries.sorted { $0.1 > $1.1 }.prefix(128)
        }
        func json(_ data: Data) -> JSON? { (try? JSONSerialization.jsonObject(with: data)) as? JSON }
        if agents.contains(.claude) {
        let claude = root + "/.claude/sessions/"
        for (name, date) in newest(claude, type: .typeRegular, suffix: ".json") {
            guard !isCancelled() else { return result }
            guard let file = FileHandle(forReadingAtPath: claude + name) else { continue }
            defer { try? file.close() }
            guard let obj = json(file.readData(ofLength: 32768)), let id = obj["sessionId"] as? String,
                  let pid = obj["pid"] as? Int32, pid > 1, let start = processStart(pid),
                  ["busy", "running"].contains(obj["status"] as? String ?? "") else { continue }
            if let recorded = obj["startedAt"] as? Double, abs(start - recorded / 1000) > 120 { continue }
            var e = Event(agent: .claude, id: id, event: .working)
            e.workspace = obj["cwd"] as? String; e.pid = pid; e.host_app = terminalInfo(from: pid).host; e.ts = nil
            result.append((e, date))
        }
        }
        func log(_ path: String, agent: Agent, id: String, host: String? = nil, pid: Int32? = nil) {
            guard !isCancelled() else { return }
            guard let date = recent(path), let file = FileHandle(forReadingAtPath: path) else { return }
            defer { try? file.close() }
            guard let size = try? file.seekToEnd() else { return }
            try? file.seek(toOffset: size > 65536 ? size - 65536 : 0)
            let lines = file.readData(ofLength: 65536).split(separator: 10).reversed()
            for line in lines {
                guard let row = json(Data(line)) else { continue }
                let body = row["payload"] as? JSON ?? row
                let kind = (body["type"] as? String ?? row["hookEventName"] as? String ?? "").lowercased()
                if ["task_complete","turn_aborted","turn_end","stop","error","finish","session_end"].contains(kind) { return }
                // Antigravity's PLANNER_RESPONSE is terminal only when DONE with no tool
                // calls; running/pending or pending tool calls mean an active round.
                if kind == "planner_response" {
                    let calls = body["tool_calls"] as? [Any]
                    let status = (body["status"] as? String)?.lowercased()
                    if (calls?.isEmpty ?? true) && status != "running" && status != "pending" { return }
                }
                if ["task_started","turn_started","preinvocation","pretooluse","user_input","tool_call","function_call","planner_response"].contains(kind) {
                    var e = Event(agent: agent, id: id, event: .working)
                    e.ts = nil; e.workspace = body["cwd"] as? String
                    e.host_app = host; e.pid = pid
                    result.append((e, date)); return
                }
                if kind == "message" && body["role"] as? String == "assistant" { return }
            }
        }
        if agents.contains(.antigravity) {
        for host in Agent.antigravity.bundleIDs {
            guard !isCancelled() else { return result }
            guard let pid = hosts[host], pid > 1, kill(pid, 0) == 0 else { continue }
            let folder = host == "com.google.antigravity-ide" ? "antigravity-ide" : "antigravity"
            let brain = root + "/.gemini/" + folder + "/brain/"
            for (id, _) in newest(brain, type: .typeDirectory) {
                guard !isCancelled() else { return result }
                guard !isSubagent(root: root, folder: folder, id: id) else { continue }
                log(brain + id + "/.system_generated/logs/transcript.jsonl", agent: .antigravity, id: id, host: host, pid: pid)
            }
        }
        }
        // Codex rollouts put session_meta (cwd) and task_started near the start, then append
        // far more than the 64 KiB tail during a long turn. Read a bounded head + tail so an
        // active long session is not missed, and anchor it to a live process whose cwd matches
        // the rollout's recorded cwd. Otherwise a killed CLI can resurface as a ghost card.
        let codexTerminals: Set<String> = ["task_complete","turn_aborted","turn_end","stop","error","finish","session_end"]
        let codexActive: Set<String> = ["task_started","turn_started","preinvocation","pretooluse","user_input","tool_call","function_call",
                                        "item_completed","token_count","custom_tool_call","custom_tool_call_output"]
        func codexRows(_ file: FileHandle, from start: UInt64, count: Int, dropFirst: Bool, dropLast: Bool) -> [JSON] {
            guard (try? file.seek(toOffset: start)) != nil else { return [] }
            var data = file.readData(ofLength: count)
            if dropFirst, let nl = data.firstIndex(of: 10) { data = data[data.index(after: nl)...] }
            if dropLast, let nl = data.lastIndex(of: 10) { data = data[..<nl] }
            return data.split(separator: 10).compactMap { json(Data($0)) }
        }
        func codexCwd(_ row: JSON) -> String? {
            let body = row["payload"] as? JSON ?? row
            guard let cwd = body["cwd"] as? String, !cwd.isEmpty else { return nil }
            return cwd
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyy/MM/dd"
        if agents.contains(.codex) {
        for day in [Date(), Date().addingTimeInterval(-86400)] {
            guard !isCancelled() else { return result }
            let dir = root + "/.codex/sessions/" + formatter.string(from: day) + "/"
            for name in names(dir).sorted(by: >).prefix(64) where name.hasSuffix(".jsonl") {
                guard !isCancelled() else { return result }
                let id = String(name.dropLast(6).suffix(36))
                guard UUID(uuidString: id) != nil, let date = recent(dir + name),
                      let file = FileHandle(forReadingAtPath: dir + name) else { continue }
                defer { try? file.close() }
                guard let size = try? file.seekToEnd() else { continue }
                let rows: [JSON]
                if size <= 131072 {
                    rows = codexRows(file, from: 0, count: Int(size), dropFirst: false, dropLast: false)
                } else {
                    let head = codexRows(file, from: 0, count: 65536, dropFirst: false, dropLast: true)
                    let tail = codexRows(file, from: size - 65536, count: 65536, dropFirst: true, dropLast: false)
                    rows = head + tail
                }
                var cwd: String?
                var active = false
                for row in rows {
                    if cwd == nil { cwd = codexCwd(row) }
                    let body = row["payload"] as? JSON ?? row
                    let kind = (body["type"] as? String ?? row["hookEventName"] as? String ?? "").lowercased()
                    if codexTerminals.contains(kind) { active = false }
                    else if codexActive.contains(kind) { active = true }
                }
                guard active, let cwd, let pid = runningPID(in: cwd, executableNames: ["codex"], startedBefore: date), pid > 1 else { continue }
                var e = Event(agent: .codex, id: id, event: .working)
                e.ts = nil; e.workspace = cwd; e.host_app = terminalInfo(from: pid).host; e.pid = pid
                result.append((e, date))
            }
        }
        }
        return result
    }
}
