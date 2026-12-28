import AppKit
import Shared

final class SnapshotToken: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    func cancel() { lock.lock(); stopped = true; lock.unlock() }
}

@MainActor
extension AppDelegate {
    func watchDesktop() {
        let workspace = NSWorkspace.shared
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didActivateApplicationNotification] {
            workspace.notificationCenter.addObserver(self, selector: #selector(appChanged(_:)), name: name, object: nil)
        }
        if let front = workspace.frontmostApplication {
            store.activate(aliases(front), bundleID: front.bundleIdentifier)
        }
        requestSnapshot()
    }

    private func bundleMetadata(_ app: NSRunningApplication) -> (bundleName: String?, displayName: String?, executable: String?) {
        guard let url = app.bundleURL,
              let data = try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return (nil, nil, nil)
        }
        return (plist["CFBundleName"] as? String, plist["CFBundleDisplayName"] as? String, plist["CFBundleExecutable"] as? String)
    }

    func aliases(_ app: NSRunningApplication) -> Set<String> {
        let meta = bundleMetadata(app)
        let extra = app.bundleURL.map { $0.deletingPathExtension().lastPathComponent }.map { [$0] } ?? []
        var values = HostMatch.appAliases(bundleID: app.bundleIdentifier, localizedName: app.localizedName,
                                          bundleName: meta.bundleName, displayName: meta.displayName,
                                          executableName: meta.executable, extra: extra)
        if values.contains("com.apple.terminal") { values.insert("apple_terminal") }
        if values.contains("com.googlecode.iterm2") { values.formUnion(["iterm.app", "iterm2"]) }
        if values.contains("com.microsoft.vscode") { values.insert("vscode") }
        if values.contains("dev.warp.warp-stable") { values.formUnion(["warp", "warpterminal"]) }
        if let agent = Agent.allCases.first(where: {
            HostMatch.isAgentApplication($0, bundleID: app.bundleIdentifier, aliases: values)
        }) {
            values.formUnion(agent.bundleIDs.map { $0.lowercased() })
            values.formUnion(agent.appNames.map { $0.lowercased() })
        }
        return values
    }

    @objc func appChanged(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        let active = note.name == NSWorkspace.didActivateApplicationNotification
        // Keep the last real front app while the island's own panel/menu briefly activates.
        if active, app.processIdentifier != getpid() {
            store.activate(aliases(app), bundleID: app.bundleIdentifier)
        }
        guard let id = app.bundleIdentifier else { return }
        let known = Agent.allCases.first { HostMatch.isAgentApplication($0, bundleID: id, aliases: aliases(app)) }
        let terminal = ["com.apple.Terminal", "com.googlecode.iterm2", "com.github.wez.wezterm", "com.mitchellh.ghostty", "com.microsoft.VSCode", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty"].contains(id)
        guard known != nil || terminal else { return }
        if let known { discover([known]) }
        if active, seen.insert(id).inserted {
            if terminal { discover(Agent.allCases.filter { registry.installed($0) }) }
            requestSnapshot()
        }
    }

    private func activeHosts() -> [String: Int32] {
        NSWorkspace.shared.runningApplications.reduce(into: [:]) { map, app in
            if let id = app.bundleIdentifier, Agent.antigravity.bundleIDs.contains(id), !app.isTerminated {
                map[id] = app.processIdentifier
            }
        }
    }

    func cancelSnapshot() {
        snapshot?.cancel()
        snapshot = nil
        snapshotToken?.cancel()
        snapshotToken = nil
    }

    func requestSnapshot() {
        cancelSnapshot()
        let token = SnapshotToken()
        snapshotToken = token
        let work = DispatchWorkItem { [weak self] in
            guard let self, !token.isCancelled, self.snapshotToken === token else { return }
            let timeout = store.timeout
            // Read history only for connected, non-ignored hosts. An empty set avoids
            // touching any host history at all.
            let enabled = Recovery.eligibleAgents(registry: registry, prefs: prefs)
            guard !enabled.isEmpty else { return }
            let hosts = enabled.contains(.antigravity) ? activeHosts() : [:]
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let events = Recovery.snapshot(root: home, timeout: timeout, hosts: hosts, agents: enabled,
                                               isCancelled: { token.isCancelled })
                DispatchQueue.main.async { [weak self] in
                    guard let self, !token.isCancelled, self.snapshotToken === token else { return }
                    // Re-check after the async scan: a host disconnected or ignored in the
                    // meantime must not receive a stale backfill.
                    let live = Recovery.eligibleAgents(registry: registry, prefs: prefs)
                    let liveHosts = live.contains(.antigravity) ? activeHosts() : [:]
                    for (e, date) in events where Recovery.shouldRecover(e, enabled: live, hosts: liveHosts) {
                        store.recover(e, since: date)
                    }
                }
            }
        }
        snapshot = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    private func bringToFront(_ app: NSRunningApplication) -> Bool {
        if app.isHidden { app.unhide() }
        // macOS 14 cooperative activation: make this accessory app active, yield
        // activation to the target, then let the target take focus from us.
        if !NSApp.isActive { NSApp.activate() }
        NSApp.yieldActivation(to: app)
        if app.activate(from: NSRunningApplication.current, options: [.activateAllWindows]) { return true }
        return app.activate(options: [.activateAllWindows])
    }

    private func archiveIfActive(_ app: NSRunningApplication, session: Session) {
        let active = FocusActivation.isActive(app.isActive, frontmostBundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
                                              targetBundleID: app.bundleIdentifier)
        if active { store.archiveOpened(session) }
    }

    func select(_ s: Session) {
        hover(false)
        // Background Pi runs headlessly (RPC): there is no readable window to jump back to.
        if s.background { store.archiveOpened(s); return }
        let apps = NSWorkspace.shared.runningApplications
        let app = s.destination(in: apps, aliases: aliases, bundleID: \.bundleIdentifier)
        let parts = (s.target ?? "").split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        if parts.count == 3 {
            let pane = parts[1], socket = parts[2]
            let p = Process()
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            if parts[0] == "tmux", pane.first == "%", Int(pane.dropFirst()) != nil, socket.hasPrefix("/") {
                let paths = ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", home + "/.homebrew/bin/tmux"]
                if let path = paths.first(where: FileManager.default.isExecutableFile(atPath:)) {
                    p.executableURL = URL(fileURLWithPath: path)
                    p.arguments = ["-S",socket,"select-window","-t",pane,";","select-pane","-t",pane]
                }
            } else if parts[0] == "wezterm", Int(pane) != nil, app?.bundleIdentifier == "com.github.wez.wezterm" {
                p.executableURL = app?.bundleURL?.appendingPathComponent("Contents/MacOS/wezterm")
                p.arguments = ["cli","activate-pane","--pane-id",pane]
                if socket.hasPrefix("/") { p.environment = ["WEZTERM_UNIX_SOCKET":socket] }
            }
            if p.executableURL != nil { try? p.run() }
        }
        guard let app else { return }
        let workspace = NSWorkspace.shared
        let clickedFrontPID = workspace.frontmostApplication?.processIdentifier
        let islandPID = getpid()
        let sent = bringToFront(app)
        // A sent request need not actually switch focus (even on macOS 14+); verify
        // and fall back to opening the running bundle only while the user has not
        // switched to a different non-target application.
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(sent ? 200 : 0)) { [weak self] in
            guard let self else { return }
            let current = workspace.frontmostApplication
            let active = FocusActivation.isActive(app.isActive, frontmostBundleID: current?.bundleIdentifier,
                                                  targetBundleID: app.bundleIdentifier)
            switch FocusActivation.followUp(targetActive: active, targetTerminated: app.isTerminated,
                                            hasBundleURL: app.bundleURL != nil,
                                            targetPID: app.processIdentifier,
                                            clickedFrontPID: clickedFrontPID,
                                            currentFrontPID: current?.processIdentifier,
                                            islandPID: islandPID) {
            case .archive:
                self.store.archiveOpened(s)
            case .stop:
                break
            case .openApplication:
                guard let url = app.bundleURL else { return }
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                workspace.openApplication(at: url, configuration: config) { [weak self] opened, error in
                    guard let opened, error == nil else { return }
                    DispatchQueue.main.async {
                        self?.archiveIfActive(opened, session: s)
                        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(250)) { [weak self] in
                            self?.archiveIfActive(opened, session: s)
                        }
                    }
                }
            }
        }
    }
}
