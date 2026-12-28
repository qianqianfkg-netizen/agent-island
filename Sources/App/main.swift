import AppKit
import SwiftUI
import ServiceManagement
import Shared

let resourceRoot = Bundle.main.resourceURL ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let setup = Registry(root: home, resources: resourceRoot)
umask(0o077)
let args = Array(CommandLine.arguments.dropFirst())
if args.first == "--login" {
    guard args.count == 2, ["on", "off"].contains(args[1]) else { exit(64) }
    do { try setLogin(args[1] == "on"); exit(0) }
    catch { fputs(error.localizedDescription + "\n", stderr); exit(1) }
}
if args == ["--stop"] {
    for other in NSRunningApplication.runningApplications(withBundleIdentifier: "local.agent-island")
        where other.processIdentifier != getpid() && other.bundleURL?.resolvingSymlinksInPath() == Bundle.main.bundleURL.resolvingSymlinksInPath() {
        let exited = DispatchSemaphore(value: 0)
        let source = DispatchSource.makeProcessSource(identifier: other.processIdentifier, eventMask: .exit, queue: .global())
        source.setEventHandler { exited.signal() }
        source.resume()
        defer { source.cancel() }
        if !other.isTerminated {
            guard other.terminate(), exited.wait(timeout: .now() + 4) == .success else {
                fputs("请手动退出 Agent Island 后重试。\n", stderr); exit(1)
            }
        }
    }
    exit(0)
}

func externalNotice(_ agent: Agent, connecting: Bool) -> Never {
    let zip: String
    let hostStep: String
    switch agent {
    case .dsh:
        zip = "dsh-agent-island.zip"
        hostStep = "请解压并按包内 INSTALL.md：在 DSH 桌面插件管理器选择本地插件目录并完成确认/授权，再重启 DSH；插件直接连接本机 Socket，不需要原生探针。"
    case .doubao:
        zip = "doubao-agent-island.zip"
        hostStep = "请确认 Agent Island 位于“应用程序”并保持运行，按需在菜单“管理 Agent → 原生探针…”确认安装/修复探针，再按包内 INSTALL.md 在豆包工作客户端 插件·技能·伙伴 → 插件 → 添加/上传插件 中上传个人 ZIP 并完成授权启用。"
    case .workbuddy:
        zip = "workbuddy-agent-island.zip"
        hostStep = "请确认 Agent Island 位于“应用程序”并保持运行，按需在菜单“管理 Agent → 原生探针…”确认安装/修复探针，再按包内 INSTALL.md 在 WorkBuddy 插件页面添加本地插件市场并安装启用，或使用说明中的 CLI 命令。"
    default:
        zip = ""
        hostStep = ""
    }
    print("\(agent.rawValue)：跳过自动\(connecting ? "接入" : "移除")（\(agent.name) 插件为独立下载 ZIP \(zip)，不再随主应用分发；当前不代表\(connecting ? "已接入" : "已断开")）。")
    print(hostStep)
    print("本应用不检测 \(agent.name) 版本或配置，不导出/压缩/校验插件，不会上传账号，也不会删除任何旧导出目录、未知文件或用户备份。")
    if !connecting { print("请在 \(agent.name) 插件管理中停用/卸载 agent-island；已有插件导出目录和备份原样保留。") }
    exit(0)
}

if args.first == "--connect" || args.first == "--disconnect" {
    guard args.count == 2, let agent = Agent(rawValue: args[1]) else { exit(64) }
    let connecting = args[0] == "--connect"
    if agent.isExternalPlugin { externalNotice(agent, connecting: connecting) }
    do {
        if connecting {
            let appURL = Bundle.main.bundleURL
            let probe = Probe(root: setup.root)
            if setup.connected(agent) {
                switch probe.inspect(app: appURL) {
                case .ready:
                    print("\(agent.rawValue)：已接入最新版，跳过。")
                case .missing:
                    _ = try probe.ensure(app: appURL)
                    print("\(agent.rawValue)：已接入；原生探针缺失，已安装/修复到 \(probe.link.path)（宿主配置未改写）。")
                case .wrongLocation(let message), .damaged(let message), .conflict(let message):
                    throw SetupError(message)
                }
            } else {
                try setup.attach(agent, appURL: appURL)
                print("\(agent.rawValue)：接入成功。恢复方式：./install.sh disconnect \(agent.rawValue)（原配置备份保留）。")
                if agent == .codex {
                    print("Codex 已写入 ~/.codex/hooks.json。请在 Codex CLI 执行 /hooks，或在 ChatGPT/Codex 桌面端打开 设置 > Hooks，允许 agent-island 的 Hook，Codex 才会运行未信任的 Hook。")
                }
            }
        } else if !FileManager.default.fileExists(atPath: setup.receipt(agent).path) {
            if agent == .pi && setup.piUpgradePending() {
                print("pi：未接入（无安装收据），跳过。检测到现有 Pi 扩展文件，未改动；恢复方法：先自行备份该文件到新的备份路径（不要覆盖已有备份），再手动移走或删除 \(setup.config(.pi).path)，然后执行 ./install.sh connect pi 安装新版。")
            } else {
                print("\(agent.rawValue)：未接入，跳过。")
            }
        } else {
            try setup.change(agent, remove: true)
            print("\(agent.rawValue)：已断开，原配置已恢复或保留当前内容；备份保留。共享原生探针保留（不自动删除，外置插件可能仍依赖它）。")
        }
        exit(0)
    } catch {
        let verb = connecting ? "接入" : "断开"
        fputs("\(agent.rawValue)：\(verb)失败：\(error.localizedDescription)\n", stderr)
        if connecting {
            fputs("恢复：失败项未写入或覆盖配置，新建探针已回滚，已有备份保留；修正后可重试 ./install.sh connect \(agent.rawValue)。Pi 扩展请按上方提示处理：托管旧版可先 disconnect pi 再 connect pi；手改或无收据旧文件请先备份并手动移走，如有旧收据先 disconnect pi 清理旧收据，再 connect pi。\n", stderr)
        } else {
            fputs("恢复：当前配置未被覆盖，备份保留；修正后可重试 ./install.sh disconnect \(agent.rawValue)。Pi 扩展被手改时请按上方提示先备份并手动移走文件，再 disconnect pi 清理旧收据后重试。\n", stderr)
        }
        exit(1)
    }
}

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class ClickThroughHostingView: NSHostingView<IslandView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var hover: (Bool) -> Void = { _ in }
    override func mouseEntered(with event: NSEvent) { updateHover() }
    override func mouseExited(with event: NSEvent) { updateHover() }

    private func updateHover() {
        // Resizing the tracking area can emit an exit while the pointer is still inside.
        guard let window, !window.ignoresMouseEvents else { return }
        hover(NSMouseInRect(NSEvent.mouseLocation, window.frame, false))
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let store = Store()
    let registry = setup
    var seen = Set<String>()
    var snapshot: DispatchWorkItem?
    var snapshotToken: SnapshotToken?
    var discovered = Set<Agent>()
    let prefs = UserDefaults.standard
    var server: Server?
    var panel: IslandPanel?
    var hovered = false
    var preview: DispatchWorkItem?
    var hide: DispatchWorkItem?
    var item: NSStatusItem!

    func applicationWillTerminate(_ notification: Notification) { server?.stop() }

    func applicationDidFinishLaunching(_ note: Notification) {
        prefs.register(defaults: ["minutes": 30, BackgroundArchive.key: BackgroundArchive.defaultValue])
        prefs.removeObject(forKey: "seconds") // retired approval-guess setting
        store.timeout = Double(prefs.integer(forKey: "minutes")) * 60
        store.backgroundArchive = BackgroundArchive.delay(prefs.integer(forKey: BackgroundArchive.key))
        store.changed = { [weak self] notice in self?.refresh(notice) }
        let isTest = getenv("ISLAND_TEST") != nil || args == ["--measure"]
        if let guide = Probe(root: registry.root).launchGuidance(app: Bundle.main.bundleURL,
                                                                 isBundle: Bundle.main.bundleURL.pathExtension == "app",
                                                                 isTest: isTest) {
            presentInstallGuidance(guide)
            return
        }
        do { server = try Server { [weak self] in self?.store.apply($0) } }
        catch { NSLog("Agent Island: %@", error.localizedDescription); NSApp.terminate(nil); return }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "capsule", accessibilityDescription: "Agent Island 设置与接入")
        item.button?.toolTip = "Agent Island：点击打开设置与接入 Agent"
        item.menu = NSMenu()
        item.menu?.delegate = self
        if getenv("ISLAND_TEST") == nil || args == ["--measure"] { watchDesktop() }
        #if DEBUG
        if CommandLine.arguments.contains("--measure"), getenv("ISLAND_TEST") != nil { measureIdle() }
        #endif
        NotificationCenter.default.addObserver(self, selector: #selector(layout), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        #if DEBUG
        if getenv("ISLAND_TEST") != nil { enableSnapshots() }
        #endif
    }

    #if DEBUG
    // Opt-in test harness sampling; never shipped in a release binary.
    func measureIdle() {
        for delay in [2, 5, 8, 12] {
            DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(delay)) {
                var info = rusage_info_v2()
                let result = withUnsafeMutablePointer(to: &info) { p in
                    p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V2, $0) }
                }
                guard result == 0 else { exit(1) }
                let cpu = Double(clock()) / Double(CLOCKS_PER_SEC)
                print(delay, info.ri_phys_footprint, info.ri_resident_size, cpu, self.panel != nil, self.store.counts)
                fflush(stdout)
                if delay == 12 { NSApp.terminate(nil) }
            }
        }
    }
    #endif

    #if DEBUG
    var signals: [DispatchSourceSignal] = []
    func enableSnapshots() {
        for sig in [SIGUSR1, SIGUSR2, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                guard let self else { return }
                if sig == SIGUSR1 { hover(!hovered) }
                if sig == SIGHUP { store.activate(["test.terminal"]) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    print("panel", self.panel?.isVisible == true, self.store.counts, self.panel?.frame ?? .zero)
                    fflush(stdout)
                    guard let host = self.panel?.contentView, let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
                    host.cacheDisplay(in: host.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: home + "/snapshot.png"))
                }
            }
            signals.append(source); source.resume()
        }
    }
    #endif

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        management(menu)
        add("登录时启动", #selector(toggleLogin), "login", SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        func add(_ title: String, _ action: Selector, _ key: String, _ checked: Bool) {
            let row = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            row.target = self; row.representedObject = key; row.state = checked ? .on : .off
        }
        add("全部静音", #selector(toggle), "muted", prefs.bool(forKey: "muted"))
        for status in [Status.pending, .error, .done] {
            let key = "silent." + status.rawValue
            add(status.label + "提示音", #selector(toggle), key, !prefs.bool(forKey: key))
        }
        menu.addItem(.separator())
        for (title, key, options) in [("静默归档（分钟）", "minutes", [10,30,60,120])] {
            let sub = NSMenu()
            menu.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = sub
            for value in options {
                let row = sub.addItem(withTitle: String(value), action: #selector(setTime), keyEquivalent: "")
                row.target = self; row.representedObject = key; row.tag = value
                row.state = prefs.integer(forKey: key) == value ? .on : .off
            }
        }
        // Background Pi normal completion only: immediate, 5s (default), 15s, 30s, 1m, never.
        let bgSub = NSMenu()
        menu.addItem(withTitle: "后台任务完成后归档", action: nil, keyEquivalent: "").submenu = bgSub
        let bgValue = prefs.integer(forKey: BackgroundArchive.key)
        for (title, value) in BackgroundArchive.options {
            let row = bgSub.addItem(withTitle: title, action: #selector(setBackgroundArchive), keyEquivalent: "")
            row.target = self; row.tag = value
            row.state = bgValue == value ? .on : .off
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 Agent Island", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc func toggle(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        prefs.set(!prefs.bool(forKey: key), forKey: key)
    }
    @objc func toggleLogin(_ sender: NSMenuItem) {
        do { try setLogin(sender.state != .on) }
        catch { NSAlert(error: error).runModal() }
    }
    @objc func setTime(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        prefs.set(sender.tag, forKey: key)
        store.timeout = Double(prefs.integer(forKey: "minutes")) * 60
    }
    @objc func setBackgroundArchive(_ sender: NSMenuItem) {
        prefs.set(sender.tag, forKey: BackgroundArchive.key)
        store.backgroundArchive = BackgroundArchive.delay(sender.tag)
    }

    func refresh(_ notice: Session?) {
        if let s = notice {
            // Background Pi normal completion is silent by default; errors and pending
            // still alert, as do foreground agents' completions.
            if !prefs.bool(forKey: "muted"), !prefs.bool(forKey: "silent." + s.status.rawValue), getenv("ISLAND_TEST") == nil,
               !s.defaultSilent {
                NSSound(named: s.status == .pending ? "Funk" : s.status == .error ? "Basso" : "Glass")?.play()
            }
            preview?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.preview = nil; self?.layout() }
            preview = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
        }
        layout()
    }

    func hover(_ inside: Bool) {
        guard hovered != inside else { return }
        hovered = inside
        if inside { store.pruneDead() }
        else { preview?.cancel(); preview = nil }
        layout()
    }

    @objc func layout() {
        hide?.cancel(); hide = nil
        guard !store.sessions.isEmpty, let screen = NSScreen.screens.first else {
            guard let panel else { return }
            preview?.cancel(); preview = nil; hovered = false
            panel.ignoresMouseEvents = true
            panel.animator().alphaValue = 0
            let work = DispatchWorkItem { [weak self] in
                self?.panel?.orderOut(nil); self?.panel = nil; self?.hide = nil
            }
            hide = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
            return
        }
        let open = hovered || preview != nil
        let frame = screen.frame
        var notch: CGFloat = 0
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            notch = max(0, frame.width - l.width - r.width)
        }
        let bar = max(26, screen.safeAreaInsets.top)
        let width = open ? max(432, notch + 176) : (notch > 0 ? notch + 168 : 138)
        let height = bar + (open ? CGFloat(min(store.sessions.count, 6) * 58 + 10) : 0)
        let rect = NSRect(x: frame.midX - width / 2, y: frame.maxY - height, width: width, height: height)
        let counts = store.counts
        let view = IslandView(rows: store.ordered, counts: counts, notch: notch, bar: bar, expanded: open,
                              updateInfo: store.updateInfo,
                              updateCodexInfo: store.updateCodexInfo,
                              select: { [weak self] in self?.select($0) }, close: { [weak self] in self?.store.archive($0.id) })
        if let panel, let host = panel.contentView as? ClickThroughHostingView {
            panel.ignoresMouseEvents = false
            panel.animator().alphaValue = 1
            host.rootView = view
            if panel.frame != rect {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.16
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().setFrame(rect, display: true)
                }
            }
        } else {
            let p = IslandPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.hidesOnDeactivate = false
            p.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            let host = ClickThroughHostingView(rootView: view)
            host.sizingOptions = []
            host.hover = { [weak self] in self?.hover($0) }
            host.addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited], owner: host, userInfo: nil))
            p.contentView = host; p.setFrame(rect, display: true)
            panel = p; p.orderFrontRegardless()
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
