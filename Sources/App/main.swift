import AppKit
import SwiftUI
import ServiceManagement
import Shared

let resourceRoot = Bundle.main.resourceURL ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let setup = Registry(root: home, resources: resourceRoot)
umask(0o077)
let args = Array(CommandLine.arguments.dropFirst())
if args == ["--check-dsh"] {
    if setup.connected(.dsh) {
        fputs("请先执行 ./install.sh disconnect dsh 备份，并在 DSH 插件管理器中移除 dsh-agent-island。\n", stderr)
        exit(1)
    }
    exit(0)
}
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
func runDSH(_ connecting: Bool) -> Never {
    let appURL = Bundle.main.bundleURL
    do {
        let plan = try DSHPlugin.plan(root: setup.root, resources: setup.resources, appURL: appURL)
        if !connecting {
            if case .notInstalled = plan.state {
                print("dsh：跳过（未检测到 DSH，未修改任何配置）。")
                exit(0)
            }
            let backup = try setup.backupDSH()
            print("dsh：跳过自动移除（未直接改写 DSH 配置，当前不代表已断开）。")
            print("插件目录：\(plan.pluginPath)")
            print("配置备份：\(backup.summary)")
            print("请在 DSH 桌面插件管理器中移除 dsh-agent-island，然后重启 DSH。")
            exit(0)
        }
        switch plan.state {
        case .notInstalled:
            fputs("dsh：未检测到 DSH 桌面应用或配置，未备份或修改任何配置，也未安装插件。\n随包插件目录：\(plan.pluginPath)\n恢复：请先安装 DSH 桌面版，再执行 ./install.sh connect dsh，或在 Agent Island 菜单“管理 Agent → DSH → 安装/更新 DSH 插件…”中按提示操作。\n", stderr)
            exit(1)
        case .fresh(let version):
            let backup = try setup.backupDSH()
            print("dsh：跳过自动安装（需在 DSH 桌面插件管理器中确认，当前不代表安装完成）。")
            print("随包插件：dsh-agent-island \(version)")
            print("插件目录：\(plan.pluginPath)")
            print("配置备份：\(backup.summary)")
            print(plan.installSteps)
            print("恢复：如误操作或需移除，在 DSH 插件管理器中移除 dsh-agent-island；应用未直接改写 DSH 配置。")
            exit(0)
        case .existing(let spec, let installedVersion):
            let backup = try setup.backupDSH()
            print("dsh：跳过自动安装（检测到已有 dsh-agent-island，未自动覆盖或更新；当前不代表安装完成）。")
            print("状态：\(plan.stateDescription)")
            print("已有记录：\(spec)；已安装版本：\(installedVersion ?? "未知")；随包版本：\(plan.bundledVersion)")
            print("插件目录：\(plan.pluginPath)")
            print("配置备份：\(backup.summary)")
            print(plan.installSteps)
            print("恢复：如误操作或需移除，在 DSH 插件管理器中移除 dsh-agent-island；应用未直接改写 DSH 配置。")
            exit(0)
        }
    } catch {
        let verb = connecting ? "准备" : "检查"
        fputs("dsh：\(verb)失败：\(error.localizedDescription)\n恢复：未修改 DSH 宿主配置；已生成的备份保留；修正后重试 ./install.sh \(connecting ? "connect" : "disconnect") dsh。\n", stderr)
        exit(1)
    }
}

func runPlugin(_ host: PluginHost, connecting: Bool) -> Never {
    let appURL = Bundle.main.bundleURL
    do {
        if !connecting {
            let removed = try PluginIntegration.removeExport(root: setup.root, host: host)
            print("\(host.agent.rawValue)：跳过自动移除（未直接改写宿主配置，当前不代表已断开）。")
            if removed.isEmpty {
                print("未发现由 Agent Island 导出的 \(host.displayName) 插件包。")
            } else {
                print("已清理导出包：\(removed.joined(separator: "、"))")
            }
            if host == .doubao {
                print("请在豆包工作客户端 插件·技能·伙伴 → 插件 管理中停用/移除 agent-island。")
            } else {
                print("请在 WorkBuddy 插件管理中停用/卸载 agent-island，或执行 /plugin uninstall agent-island@agent-island-local。")
            }
            exit(0)
        }
        let plan = try PluginIntegration.plan(root: setup.root, resources: setup.resources, appURL: appURL, host: host)
        if case .notInstalled = plan.state {
            let names = host.appNames.map { $0 + ".app" }.joined(separator: " / ")
            fputs("\(host.agent.rawValue)：未检测到 \(host.displayName) 桌面应用（\(names)），未导出或修改任何配置。\n随包插件目录：\(plan.integrationPath)\n恢复：请先安装 \(host.displayName) 桌面版，再执行 ./install.sh connect \(host.agent.rawValue)，或在 Agent Island 菜单“管理 Agent → \(host.displayName) → 准备\(host.displayName)插件…”中按提示操作。\n", stderr)
            exit(1)
        }
        let probe = Probe(root: setup.root)
        let createdProbe = try probe.ensure(app: appURL)
        let result: PluginExportResult
        do {
            result = try PluginIntegration.export(root: setup.root, resources: setup.resources, appURL: appURL, host: host)
        } catch {
            if createdProbe { _ = probe.removeIfOwned(app: appURL) }
            throw error
        }
        print("\(host.agent.rawValue)：跳过自动安装（需在 \(host.displayName) 插件管理中确认，当前不代表安装完成）。")
        if createdProbe { print("原生探针：已安装到 \(probe.link.path)") }
        print("状态：已导出 agent-island \(result.version)（仍需在 \(host.displayName) 插件管理中确认；不代表已接入）")
        print("插件目录：\(result.pluginPath)")
        if let marketplace = result.marketplacePath { print("本地插件市场：\(marketplace)") }
        print("插件 ZIP：\(result.zipPath)")
        print("备份：\(result.backupSummary)")
        print("配置预览：")
        print(result.preview)
        print(result.steps)
        print("恢复：不修改宿主配置；在宿主插件管理中停用/卸载 agent-island；导出包可用 ./install.sh disconnect \(host.agent.rawValue) 清理（已有备份保留）。")
        exit(0)
    } catch {
        let verb = connecting ? "准备" : "检查"
        fputs("\(host.agent.rawValue)：\(verb)失败：\(error.localizedDescription)\n恢复：未修改宿主配置；已有导出备份保留；修正后重试 ./install.sh \(connecting ? "connect" : "disconnect") \(host.agent.rawValue)。\n", stderr)
        exit(1)
    }
}

if args.first == "--connect" || args.first == "--disconnect" {
    guard args.count == 2, let agent = Agent(rawValue: args[1]) else { exit(64) }
    let connecting = args[0] == "--connect"
    if agent == .dsh { runDSH(connecting) }
    if let host = PluginHost(agent: agent) { runPlugin(host, connecting: connecting) }
    do {
        if connecting && setup.connected(agent) {
            print("\(agent.rawValue)：已接入最新版，跳过。")
        } else if !connecting && !FileManager.default.fileExists(atPath: setup.receipt(agent).path) {
            if agent == .pi && setup.piUpgradePending() {
                print("pi：未接入（无安装收据），跳过。检测到现有 Pi 扩展文件，未改动；恢复方法：先自行备份该文件到新的备份路径（不要覆盖已有备份），再手动移走或删除 \(setup.config(.pi).path)，然后执行 ./install.sh connect pi 安装新版。")
            } else {
                print("\(agent.rawValue)：未接入，跳过。")
            }
        } else {
            try setup.change(agent, remove: !connecting)
            if connecting {
                print("\(agent.rawValue)：接入成功。恢复方式：./install.sh disconnect \(agent.rawValue)（原配置备份保留）。")
                if agent == .codex {
                    print("Codex 已写入 ~/.codex/hooks.json。请在 Codex CLI 执行 /hooks，或在 ChatGPT/Codex 桌面端打开 设置 > Hooks，允许 agent-island 的 Hook，Codex 才会运行未信任的 Hook。")
                }
            } else {
                print("\(agent.rawValue)：已断开，原配置已恢复或保留当前内容；备份保留。")
            }
        }
        exit(0)
    } catch {
        let verb = connecting ? "接入" : "断开"
        fputs("\(agent.rawValue)：\(verb)失败：\(error.localizedDescription)\n", stderr)
        if connecting {
            fputs("恢复：失败项未写入或覆盖配置，已有备份保留；修正后可重试 ./install.sh connect \(agent.rawValue)。Pi 扩展请按上方提示处理：托管旧版可先 disconnect pi 再 connect pi；手改或无收据旧文件请先备份并手动移走后再 connect pi。\n", stderr)
        } else {
            fputs("恢复：当前配置未被覆盖，备份保留；修正后可重试 ./install.sh disconnect \(agent.rawValue)。Pi 扩展被手改时请按上方提示先备份并手动移走文件。\n", stderr)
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
