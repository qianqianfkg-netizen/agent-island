import Foundation
import Shared

enum BackgroundArchive {
    static let key = "backgroundArchiveSeconds"
    static let defaultValue = 5
    static let options: [(title: String, value: Int)] = [
        ("立即", 0), ("5 秒", 5), ("15 秒", 15), ("30 秒", 30), ("1 分钟", 60), ("永不", -1)
    ]
    // Negative means never; zero means immediately; positive values are seconds.
    static func delay(_ value: Int) -> TimeInterval { value < 0 ? -1 : Double(value) }
}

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
    var codexInfo: CodexInfo?
    var tool: String?
    var summary: String?
    var pid: Int32?
    var host: String?
    var target: String?
    // Explicitly reported by the Pi extension only when ctx.mode === "rpc".
    var background = false
    // Single background normal-completion deadline; nil when not scheduled.
    var autoArchiveAt: Date?
    var unread: Bool { status == .done || status == .error }
    var backgroundBadge: String? { background ? "后台" : nil }
    // Background normal completions are silent by default; errors and pending still alert.
    var defaultSilent: Bool { background && status == .done }
    // Incremented only by real activity after a terminal event. Duplicate terminal
    // events keep it, so a row the user has already clicked stays identifiable.
    var generation: UInt64 = 0
    // Seconds elapsed for the current turn once it reaches a terminal state.
    // Nil while running/waiting so the live timer keeps counting.
    var frozenElapsed: TimeInterval?

    var elapsedText: String? {
        guard let frozenElapsed else { return nil }
        let total = max(0, Int(frozenElapsed))
        let hours = total / 3600, minutes = (total % 3600) / 60, seconds = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }

    var project: String {
        // Codex's first line is always the workspace directory; a hook title may be a prompt.
        if agent != .antigravity && agent != .dsh && agent != .pi && agent != .codex, let title { return title }
        if let name = agyInfo?.project { return name }
        if let url = URL(string: workspace), url.isFileURL { return url.lastPathComponent }
        return (workspace as NSString).lastPathComponent
    }

    var chatTitle: String? {
        switch agent {
        case .antigravity: agyInfo?.title ?? title
        case .dsh, .pi: title
        case .codex: codexInfo?.name // confirmed session name only; never a prompt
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
        if let host, !host.isEmpty,
           let exact = apps.first(where: { HostMatch.host(host, matches: aliases($0)) }) { return exact }
        if let bundle = apps.first(where: { app in
            guard let id = bundleID(app)?.lowercased() else { return false }
            return agent.bundleIDs.contains { $0.lowercased() == id }
        }) { return bundle }
        // Unknown/changed bundle ID and a localized or helper host name: identify the app
        // by its own aliases against the agent's canonical application names.
        return apps.first { HostMatch.isAgentApplication(agent, bundleID: bundleID($0), aliases: aliases($0)) }
    }
}

// Confined to the main dispatch queue. No client descriptor enters the store.
final class Store {
    var foreground = Set<String>()
    private var foregroundBundleID: String?
    private var foregroundAgents = Set<Agent>()
    private var dismissed: [String: (date: Date, timestamp: Int64?)] = [:]
    private struct TurnMark {
        var terminal: Status?
        var terminalTS: Int64?
        var activity = false
        var generation: UInt64 = 0
    }
    private var turns: [String: TurnMark] = [:]

    func activate(_ names: Set<String>, bundleID: String? = nil) {
        foreground = Set(names.map { $0.lowercased() })
        foregroundBundleID = bundleID?.lowercased()
        foregroundAgents = Set(Agent.allCases.filter {
            HostMatch.isAgentApplication($0, bundleID: bundleID, aliases: foreground)
        })
        for s in Array(sessions.values) where s.status == .done && !s.background && isFront(s) { archive(s.id) }
    }

    private func isFront(_ s: Session) -> Bool {
        if let host = s.host, !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if HostMatch.host(host, matches: foreground) { return true }
            // A concrete other host (e.g. Terminal/VSCode/IDE or another Agent's desktop
            // app) must not clear by Agent-level fallback when its desktop app opens.
            if HostMatch.isKnownOtherHost(host, excluding: s.agent) { return false }
        }
        if foregroundAgents.contains(s.agent) { return true }
        if let id = foregroundBundleID,
           s.agent.bundleIDs.contains(where: { $0.lowercased() == id }) { return true }
        return false
    }

    func recover(_ e: Event, since: Date) {
        guard sessions[e.key] == nil, dismissed[e.key] == nil, since.timeIntervalSinceNow > -timeout else { return }
        apply(e, now: since)
    }
    private var waiting: [String: [String: String]] = [:]

    private func cancel(_ key: String) {
        waiting[key] = nil
    }

    // Keep parallel tool calls distinct. An unrelated PostToolUse must not clear a question.
    private func infer(_ e: Event) -> String? {
        let key = e.key, tool = e.tool ?? "", call = e.call_id ?? tool
        switch e.event {
        case .tool_end, .tool_start:
            if call.isEmpty { cancel(key); return nil }
            waiting[key]?[call] = nil
            if e.event == .tool_start {
                if tool == "ask_question" {
                    waiting[key, default: [:]][call] = "等待回答问题"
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
    // Background normal completion auto-archive delay. 0 = immediately, negative = never.
    var backgroundArchive: TimeInterval = 5 { didSet { updateBackgroundDeadlines() } }
    private var expiry: DispatchSourceTimer?
    var counts: [Int] {
        sessions.values.reduce(into: [0, 0, 0]) { counts, item in
            counts[item.status == .running ? 0 : item.status == .done ? 2 : 1] += 1
        }
    }

    private func scheduleExpiry() {
        expiry?.cancel()
        expiry = nil
        var next: Date?
        for s in sessions.values {
            let deadline: Date?
            if let at = s.autoArchiveAt { deadline = at }
            else if !s.unread { deadline = s.updated.addingTimeInterval(timeout) }
            else { deadline = nil }
            if let deadline, next == nil || deadline < next! { next = deadline }
        }
        guard let first = next else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(wallDeadline: .now() + max(0, first.timeIntervalSinceNow))
        timer.setEventHandler { [weak self] in self?.expire() }
        expiry = timer
        timer.resume()
    }

    private func updateBackgroundDeadlines() {
        var immediate: [String] = []
        for id in Array(sessions.keys) {
            guard var s = sessions[id], s.background, s.status == .done else { continue }
            if backgroundArchive < 0 { s.autoArchiveAt = nil }
            else if backgroundArchive == 0 { immediate.append(id); continue }
            else { s.autoArchiveAt = s.updated.addingTimeInterval(backgroundArchive) }
            sessions[id] = s
        }
        for id in immediate { archive(id) }
        scheduleExpiry()
    }

    func expire(now: Date = Date()) {
        for id in Array(sessions.keys) {
            guard let s = sessions[id] else { continue }
            if let at = s.autoArchiveAt, now >= at { archive(id) }
            else if !s.unread && now.timeIntervalSince(s.updated) >= timeout { archive(id) }
        }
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

    // Optional so a cleared session name (CodexInfo(name: nil)) or an absent row can
    // remove a stale title. The updated/host guards still discard late results.
    func updateCodexInfo(_ info: CodexInfo?, for row: Session) {
        guard var current = sessions[row.id], current.updated == row.updated, current.host == row.host,
              current.codexInfo != info else { return }
        current.codexInfo = info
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
        // Any harness can emit repeated terminal events for one turn (a main completion
        // plus settling background work). Without new activity in between, a repeat adds
        // no new information: it must not refresh a card the user is about to click, nor
        // resurrect one already dismissed. A real new turn always emits working/tool
        // activity first, which clears this guard.
        if let mark = turns[e.key], !mark.activity,
           let repeated: Status = e.event == .done ? .done : (e.event == .error ? .error : nil),
           mark.terminal == repeated { return }
        let old = sessions[e.key]
        if let last = old?.timestamp ?? dismissed[e.key]?.timestamp, let incoming = e.ts {
            if last > incoming { return }
            // Independent native probes can share a millisecond. A terminal event wins that tie.
            if last == incoming, e.event == .tool_end, old == nil || old?.unread == true { return }
        }
        // A late replay of an older terminal edge must not overwrite a newer one:
        // flipping done↔error changes the generation and breaks the clicked snapshot.
        if let mark = turns[e.key], !mark.activity, mark.terminal != nil, let incoming = e.ts,
           let terminalTS = mark.terminalTS, incoming < terminalTS { return }
        let inferred = e.agent == .antigravity ? infer(e) : nil
        var status: Status
        switch e.event {
        case .session_end:
            // The turn is closed, but a late completion should still be allowed through.
            // A background normal completion keeps its scheduled deadline (even if Pi exits);
            // its timer still removes the card, while error/pending stay for manual close.
            turns[e.key]?.activity = false
            if old?.unread != true { archive(e.key, timestamp: e.ts) }
            else if let background = e.background, old?.background != background {
                // A root Pi event can switch mode before Pi exits: an interactive card is no
                // longer background, while an RPC card leaving its background countdown keeps it.
                sessions[e.key]?.background = background
                if !background { sessions[e.key]?.autoArchiveAt = nil }
                scheduleExpiry()
            }
            return
        case .session_start, .working, .tool_start, .tool_end: status = .running
        case .pending: status = .pending
        case .error: status = .error
        case .done: status = .done
        }
        dismissed[e.key] = nil
        if inferred != nil { status = .pending }
        var generation: UInt64 = 0
        if status == .done || status == .error {
            if turns.count >= 512, let oldest = turns.min(by: { ($0.value.terminalTS ?? 0) < ($1.value.terminalTS ?? 0) }) {
                turns[oldest.key] = nil
            }
            generation = turns[e.key]?.generation ?? 0
            turns[e.key] = TurnMark(terminal: status, terminalTS: e.ts, activity: false, generation: generation)
        } else {
            generation = (turns[e.key]?.generation ?? 0) &+ 1
            turns[e.key] = TurnMark(terminal: nil, terminalTS: nil, activity: true, generation: generation)
        }
        var s = old ?? Session(id: e.key, agent: e.agent, status: status, since: now, updated: now)
        s.generation = generation
        let wasTerminal = s.status == .done || s.status == .error
        if status == .done || status == .error {
            if wasTerminal, let frozen = s.frozenElapsed {
                s.frozenElapsed = frozen
            } else {
                s.frozenElapsed = max(0, now.timeIntervalSince(s.since))
            }
        } else {
            s.frozenElapsed = nil
        }
        if status != s.status { s.since = now }
        s.status = status
        s.updated = now
        s.timestamp = e.ts ?? s.timestamp
        // Background is explicit Pi-RPC only. A root Pi event carries true/false, so the
        // same session id switching to interactive/unknown clears the mode; folded child
        // events leave background nil and never change the parent's mode.
        if e.agent == .pi, let background = e.background { s.background = background }
        // Any accepted event replaces the previous normal-completion countdown. Only a
        // background Pi normal done schedules a new one; repeated done never reaches here.
        s.autoArchiveAt = nil
        if e.agent == .pi, s.background, status == .done {
            if backgroundArchive == 0 { archive(e.key, timestamp: s.timestamp); return }
            if backgroundArchive > 0 { s.autoArchiveAt = now.addingTimeInterval(backgroundArchive) }
        }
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
        if status == .done && !s.background && isFront(s) { archive(s.id, timestamp: s.timestamp); return }
        sessions[e.key] = s
        scheduleExpiry()
        changed(old?.status != status && status != .running ? s : nil)
    }

    func archiveOpened(_ opened: Session) {
        guard opened.unread, let current = sessions[opened.id], current.status == opened.status else { return }
        // Any harness may emit a duplicate terminal event after the row is drawn;
        // generation stays stable across those, unlike updated/timestamp.
        guard current.generation == opened.generation else { return }
        archive(opened.id)
    }

    func archive(_ id: String, timestamp: Int64? = nil) {
        cancel(id)
        if dismissed.count >= 512, let oldest = dismissed.min(by: { $0.value.date < $1.value.date }) { dismissed[oldest.key] = nil }
        dismissed[id] = (Date(), timestamp ?? sessions[id]?.timestamp)
        if sessions.removeValue(forKey: id) != nil { scheduleExpiry(); changed(nil) }
    }
}
