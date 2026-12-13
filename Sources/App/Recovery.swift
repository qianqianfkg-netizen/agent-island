import Foundation
import Shared

// Bounded snapshots only. A recent log alone does not prove activity.
enum Recovery {
    typealias JSON = [String: Any]
    static func snapshot(root: String, timeout: TimeInterval, hosts: [String: Int32]) -> [(Event, Date)] {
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
        let claude = root + "/.claude/sessions/"
        for (name, date) in newest(claude, type: .typeRegular, suffix: ".json") {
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
        func log(_ path: String, agent: Agent, id: String, host: String? = nil, pid: Int32? = nil,
                 anchor: ((JSON) -> (host: String, pid: Int32)?)? = nil) {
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
                if ["task_started","turn_started","preinvocation","pretooluse","user_input","tool_call","function_call"].contains(kind) {
                    var e = Event(agent: agent, id: id, event: .working)
                    e.ts = nil; e.workspace = body["cwd"] as? String
                    if let found = anchor?(row) { e.host_app = found.host; e.pid = found.pid }
                    else { e.host_app = host; e.pid = pid }
                    result.append((e, date)); return
                }
                if kind == "message" && body["role"] as? String == "assistant" { return }
            }
        }
        for host in Agent.antigravity.bundleIDs {
            guard let pid = hosts[host], pid > 1, kill(pid, 0) == 0 else { continue }
            let folder = host == "com.google.antigravity-ide" ? "antigravity-ide" : "antigravity"
            let brain = root + "/.gemini/" + folder + "/brain/"
            for (id, _) in newest(brain, type: .typeDirectory) {
                log(brain + id + "/.system_generated/logs/transcript.jsonl", agent: .antigravity, id: id, host: host, pid: pid)
            }
        }
        // A fresh transcript alone does not prove a live Codex session. Anchor recovery to a
        // process whose cwd matches the rollout; otherwise a killed CLI can resurface as a
        // "running" ghost card that hover-time PID checks cannot retire.
        func liveCodex(_ row: JSON) -> (host: String, pid: Int32)? {
            let body = row["payload"] as? JSON ?? row
            guard let cwd = body["cwd"] as? String, !cwd.isEmpty,
                  let pid = runningPID(in: cwd), pid > 1,
                  let host = terminalInfo(from: pid).host else { return nil }
            return (host, pid)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyy/MM/dd"
        for day in [Date(), Date().addingTimeInterval(-86400)] {
            let dir = root + "/.codex/sessions/" + formatter.string(from: day) + "/"
            for name in names(dir).sorted(by: >).prefix(64) where name.hasSuffix(".jsonl") {
                let id = String(name.dropLast(6).suffix(36))
                guard UUID(uuidString: id) != nil else { continue }
                log(dir + name, agent: .codex, id: id, anchor: liveCodex)
            }
        }
        return result
    }
}
