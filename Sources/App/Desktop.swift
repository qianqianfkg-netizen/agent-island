import AppKit
import Shared

@MainActor
extension AppDelegate {
    func watchDesktop() {
        let workspace = NSWorkspace.shared
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didActivateApplicationNotification] {
            workspace.notificationCenter.addObserver(self, selector: #selector(appChanged(_:)), name: name, object: nil)
        }
        if let front = workspace.frontmostApplication { store.activate(aliases(front)) }
        requestSnapshot()
    }

    func aliases(_ app: NSRunningApplication) -> Set<String> {
        var values = Set([app.bundleIdentifier, app.localizedName, app.bundleURL?.deletingPathExtension().lastPathComponent].compactMap { $0?.lowercased() })
        if values.contains("com.apple.terminal") { values.insert("apple_terminal") }
        if values.contains("com.googlecode.iterm2") { values.formUnion(["iterm.app", "iterm2"]) }
        if values.contains("com.microsoft.vscode") { values.insert("vscode") }
        return values
    }

    @objc func appChanged(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, let id = app.bundleIdentifier else { return }
        let active = note.name == NSWorkspace.didActivateApplicationNotification
        if active { store.activate(aliases(app)) }
        let known = Agent.allCases.first { $0.bundleIDs.contains(id) }
        let terminal = ["com.apple.Terminal", "com.googlecode.iterm2", "com.github.wez.wezterm", "com.mitchellh.ghostty", "com.microsoft.VSCode", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty"].contains(id)
        guard known != nil || terminal else { return }
        if let known { discover([known]) }
        if active, seen.insert(id).inserted {
            if terminal { discover(Agent.allCases.filter { registry.installed($0) }) }
            requestSnapshot()
        }
    }

    func requestSnapshot() {
        snapshot?.cancel()
        let timeout = store.timeout
        let work = DispatchWorkItem { [weak self] in
            let events = Recovery.snapshot(root: home, timeout: timeout)
            DispatchQueue.main.async { for (e, date) in events { self?.store.recover(e, since: date) } }
        }
        snapshot = work
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3, execute: work)
    }

    func select(_ s: Session) {
        let apps = NSWorkspace.shared.runningApplications
        let app = apps.first { app in
            if let host = s.host { return aliases(app).contains(host.lowercased()) }
            return s.agent.bundleIDs.contains(app.bundleIdentifier ?? "")
        }
        let parts = (s.target ?? "").split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        if parts.count == 3 {
            let pane = parts[1], socket = parts[2]
            let p = Process()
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
        if app?.activate(options: []) == true, s.unread { store.archive(s.id) }
        hover(false)
    }
}
