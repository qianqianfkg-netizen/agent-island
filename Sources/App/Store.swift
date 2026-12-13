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
    var tool: String?
    var summary: String?
    var pid: Int32?
    var host: String?
    var target: String?
    var unread: Bool { status == .done || status == .error }
}

// Confined to the main dispatch queue. No client descriptor enters the store.
final class Store {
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
    var ordered: [Session] {
        sessions.values.sorted {
            ($0.status.priority, $0.since, $0.id) < ($1.status.priority, $1.since, $1.id)
        }
    }

    func apply(_ e: Event, now: Date = Date()) {
        guard e.v == 1, !e.session_id.isEmpty, e.session_id.utf8.count <= 512 else { return }
        let old = sessions[e.key]
        if let last = old?.timestamp, let incoming = e.ts, last > incoming { return }
        let status: Status
        switch e.event {
        case .session_end:
            if old?.unread == false { archive(e.key) }
            return
        case .session_start, .working, .tool_start, .tool_end: status = .running
        case .pending: status = .pending
        case .error: status = .error
        case .done: status = .done
        }
        var s = old ?? Session(id: e.key, agent: e.agent, status: status, since: now, updated: now)
        if status != s.status { s.since = now }
        s.status = status
        s.updated = now
        s.timestamp = e.ts ?? s.timestamp
        if let cwd = e.workspace, !cwd.isEmpty { s.workspace = cwd }
        s.title = short(e.title) ?? s.title
        s.tool = short(e.tool)
        s.summary = short(e.summary)
        if let pid = e.pid, pid > 1 { s.pid = pid }
        s.host = e.host_app ?? s.host
        s.target = e.terminal_target ?? s.target
        sessions[e.key] = s
        scheduleExpiry()
        changed(old?.status != status && status != .running ? s : nil)
    }

    func archive(_ id: String) {
        if sessions.removeValue(forKey: id) != nil { scheduleExpiry(); changed(nil) }
    }
}
