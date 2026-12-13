import Foundation
import Shared

enum Status: String {
    case running, pending, error, done
    var priority: Int {
        switch self { case .pending, .error: 0; case .running: 1; case .done: 2 }
    }
}

struct Session: Identifiable {
    let id: String
    let agent: Agent
    var status: Status
    var since: Date
    var updated: Date
    var timestamp: Int64?
    var workspace = ""
    var title: String?
    var agyInfo: AntigravityInfo?
    var tool: String?
    var summary: String?
    var pid: Int32?
    var host: String?
    var target: String?
    var unread: Bool { status == .done || status == .error }

    var project: String {
        if agent != .antigravity && agent != .dsh, let title { return title }
        if let name = agyInfo?.project { return name }
        if let url = URL(string: workspace), url.isFileURL { return url.lastPathComponent }
        return (workspace as NSString).lastPathComponent
    }

    var chatTitle: String? {
        switch agent {
        case .antigravity: agyInfo?.title ?? title
        case .dsh: title
        default: nil
        }
    }

    var activity: String { [tool, summary].compactMap { $0 }.joined(separator: " · ") }

    var detail: String {
        if agent == .dsh, status == .pending, let summary, let chatTitle, chatTitle != project {
            return "\(summary) · \(chatTitle)"
        }
        if let chatTitle, chatTitle != project, activity.isEmpty || (status == .running && summary != "工具执行失败") {
            return chatTitle
        }
        return activity
    }

    func destination<App>(in apps: [App], aliases: (App) -> Set<String>, bundleID: (App) -> String?) -> App? {
        if let host = host?.lowercased(), let exact = apps.first(where: { aliases($0).contains(host) }) { return exact }
        return apps.first { agent.bundleIDs.contains(bundleID($0) ?? "") }
    }
}

// Confined to the main dispatch queue. No client descriptor enters the store.
final class Store {
    var foreground = Set<String>()
    private var dismissed: [String: (date: Date, timestamp: Int64?)] = [:]

    func activate(_ names: Set<String>) {
        foreground = names
        for s in sessions.values where s.status == .done && isFront(s.host) { archive(s.id) }
    }

    private func isFront(_ host: String?) -> Bool {
        guard let host else { return false }
        return foreground.contains(host.lowercased())
    }

    func recover(_ e: Event, since: Date) {
        guard sessions[e.key] == nil, dismissed[e.key] == nil, since.timeIntervalSinceNow > -timeout else { return }
        apply(e, now: since)
    }
    var approvalDelay: TimeInterval = 4
    private var calls: [String: [String: DispatchWorkItem]] = [:]
    private var waiting: [String: [String: String]] = [:]

    private func cancel(_ key: String) {
        calls.removeValue(forKey: key)?.values.forEach { $0.cancel() }
        waiting[key] = nil
    }

    // Keep parallel tool calls distinct. An unrelated PostToolUse must not clear a question.
    private func infer(_ e: Event) -> String? {
        let key = e.key, tool = e.tool ?? "", call = e.call_id ?? tool
        switch e.event {
        case .tool_end, .tool_start:
            if call.isEmpty { cancel(key); return nil }
            calls[key]?.removeValue(forKey: call)?.cancel()
            waiting[key]?[call] = nil
            if e.event == .tool_start {
                if tool == "ask_question" {
                    waiting[key, default: [:]][call] = "等待回答问题"
                } else if ["run_command", "write_file", "edit_file", "call_mcp_tool"].contains(tool) || tool.hasPrefix("browser_") || tool.hasPrefix("mcp_") {
                    let work = DispatchWorkItem { [weak self] in
                        guard let self, var s = sessions[key], calls[key]?.removeValue(forKey: call) != nil else { return }
                        waiting[key, default: [:]][call] = "疑似等待审批：" + tool
                        let notify = s.status != .pending
                        if notify { s.since = Date() }
                        s.status = .pending
                        s.tool = nil
                        s.summary = short(pendingText(key))
                        sessions[key] = s
                        changed(notify ? s : nil)
                    }
                    calls[key, default: [:]][call] = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + approvalDelay, execute: work)
                }
            }
        default: cancel(key)
        }
        return pendingText(key)
    }

    private func pendingText(_ key: String) -> String? {
        let values = waiting[key]?.values
        return values?.contains("等待回答问题") == true ? "等待回答问题" : values?.first
    }
    var timeout: TimeInterval = 1800 { didSet { scheduleExpiry() } }
    private var expiry: DispatchSourceTimer?
    var counts: [Int] {
        sessions.values.reduce(into: [0, 0, 0]) { counts, item in
            counts[item.status == .running ? 0 : item.status == .done ? 2 : 1] += 1
        }
    }

    private func scheduleExpiry() {
        expiry?.cancel()
        expiry = nil
        guard let first = sessions.values.filter({ !$0.unread }).map(\.updated).min() else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(wallDeadline: .now() + max(0, timeout + first.timeIntervalSinceNow))
        timer.setEventHandler { [weak self] in self?.expire() }
        expiry = timer
        timer.resume()
    }

    func expire(now: Date = Date()) {
        for s in sessions.values where !s.unread && now.timeIntervalSince(s.updated) >= timeout { archive(s.id) }
        scheduleExpiry()
    }

    func pruneDead() {
        for s in sessions.values where !s.unread {
            if let pid = s.pid, kill(pid, 0) != 0, errno == ESRCH { archive(s.id) }
        }
    }

    deinit { expiry?.cancel() }
    private(set) var sessions: [String: Session] = [:]
    var changed: (Session?) -> Void = { _ in }

    func updateInfo(_ info: AntigravityInfo, for row: Session) {
        guard var current = sessions[row.id], current.updated == row.updated, current.host == row.host,
              current.agyInfo != info else { return }
        current.agyInfo = info
        sessions[row.id] = current
        changed(nil)
    }
    var ordered: [Session] {
        sessions.values.sorted {
            ($0.status.priority, $0.since, $0.id) < ($1.status.priority, $1.since, $1.id)
        }
    }

    func apply(_ e: Event, now: Date = Date()) {
        guard e.v == 1, !e.session_id.isEmpty, e.session_id.utf8.count <= 512 else { return }
        let old = sessions[e.key]
        if let last = old?.timestamp ?? dismissed[e.key]?.timestamp, let incoming = e.ts {
            if last > incoming { return }
            // Independent native probes can share a millisecond. A terminal event wins that tie.
            if last == incoming, e.event == .tool_end, old == nil || old?.unread == true { return }
        }
        let inferred = e.agent == .antigravity ? infer(e) : nil
        var status: Status
        switch e.event {
        case .session_end:
            if old?.unread != true { archive(e.key, timestamp: e.ts) }
            return
        case .session_start, .working, .tool_start, .tool_end: status = .running
        case .pending: status = .pending
        case .error: status = .error
        case .done: status = .done
        }
        dismissed[e.key] = nil
        if inferred != nil { status = .pending }
        var s = old ?? Session(id: e.key, agent: e.agent, status: status, since: now, updated: now)
        if status != s.status { s.since = now }
        s.status = status
        s.updated = now
        s.timestamp = e.ts ?? s.timestamp
        if e.agent == .antigravity, let host = e.host_app,
           AntigravityInfo.folder(for: host) != AntigravityInfo.folder(for: s.host) {
            s.agyInfo = nil
            s.workspace = ""
            s.title = nil
        }
        if let cwd = e.workspace, !cwd.isEmpty { s.workspace = cwd }
        s.title = short(e.title) ?? s.title
        s.tool = inferred == nil ? short(e.tool) : nil
        s.summary = short(inferred ?? e.summary)
        if let pid = e.pid, pid > 1 { s.pid = pid }
        s.host = e.host_app ?? s.host
        s.target = e.terminal_target ?? s.target
        if status == .done && isFront(s.host) { archive(s.id, timestamp: s.timestamp); return }
        sessions[e.key] = s
        scheduleExpiry()
        changed(old?.status != status && status != .running ? s : nil)
    }

    func archiveOpened(_ opened: Session) {
        guard opened.unread, let current = sessions[opened.id], current.status == opened.status,
              current.updated == opened.updated, current.timestamp == opened.timestamp else { return }
        archive(opened.id)
    }

    func archive(_ id: String, timestamp: Int64? = nil) {
        cancel(id)
        if dismissed.count >= 512, let oldest = dismissed.min(by: { $0.value.date < $1.value.date }) { dismissed[oldest.key] = nil }
        dismissed[id] = (Date(), timestamp ?? sessions[id]?.timestamp)
        if sessions.removeValue(forKey: id) != nil { scheduleExpiry(); changed(nil) }
    }
}
