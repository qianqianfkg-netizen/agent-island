import AppKit
import Shared

@MainActor
extension AppDelegate {
    func discover(_ agents: [Agent], connected: [Agent: Bool]? = nil) {
        for a in agents where !a.isExternalPlugin && !prefs.bool(forKey: "ignored." + a.rawValue) && !(connected?[a] ?? registry.connected(a)) {
            discovered.insert(a)
        }
        item.button?.toolTip = discovered.isEmpty ? "Agent Island：点击打开设置与接入 Agent" : "发现可接入的 Agent：" + discovered.map(\.name).sorted().joined(separator: "、")
        item.button?.image = NSImage(systemSymbolName: discovered.isEmpty ? "capsule" : "capsule.fill", accessibilityDescription: item.button?.toolTip)
    }

    private func probeSummary(_ state: ProbeState) -> String {
        switch state {
        case .ready: "已就绪"
        case .missing: "未安装"
        case .wrongLocation: "安装位置需调整"
        case .damaged: "链接失效或已损坏"
        case .conflict: "同名路径冲突"
        }
    }

    func management(_ menu: NSMenu) {
        let appURL = Bundle.main.bundleURL
        let probe = Probe(root: registry.root)
        let probeState = probe.inspect(app: appURL)
        if case .wrongLocation = probeState {
            let warning = menu.addItem(withTitle: "安装位置需调整：请将 Agent Island 拖到“应用程序”文件夹后重新打开", action: nil, keyEquivalent: "")
            warning.isEnabled = false
            let openApps = menu.addItem(withTitle: "打开“应用程序”文件夹…", action: #selector(openApplicationsFolder(_:)), keyEquivalent: "")
            openApps.target = self
            let openPrivacy = menu.addItem(withTitle: "打开“隐私与安全性”…", action: #selector(openPrivacySecuritySettings(_:)), keyEquivalent: "")
            openPrivacy.target = self
            menu.addItem(.separator())
        }
        let found = Agent.allCases.filter { a in
            !a.isExternalPlugin && (registry.installed(a) || a.bundleIDs.contains { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil })
        }
        discovered.removeAll()
        let connected = Dictionary(uniqueKeysWithValues: Agent.allCases.map { ($0, registry.connected($0)) })
        discover(found, connected: connected)
        if !connected.values.contains(true) {
            let hint = menu.addItem(withTitle: "首次使用：在“管理 Agent”中选择一个 Agent，再点“一键接入…”", action: nil, keyEquivalent: "")
            hint.isEnabled = false
            menu.addItem(.separator())
        }
        let sub = NSMenu()
        menu.addItem(withTitle: discovered.isEmpty ? "管理 Agent" : "管理 Agent · \(discovered.count) 个可接入", action: nil, keyEquivalent: "").submenu = sub
        for a in Agent.allCases {
            let isConnected = connected[a] ?? false
            let managed = FileManager.default.fileExists(atPath: registry.receipt(a).path)
            let piPending = a == .pi && !isConnected && registry.piUpgradePending()
            let upgradePi = piPending && managed
            let row: NSMenuItem
            if a.isExternalPlugin {
                let state = a == .dsh ? "独立插件 · 直连 Socket" : "独立插件 · 需原生探针"
                row = sub.addItem(withTitle: a.name + "　" + state, action: nil, keyEquivalent: "")
            } else {
                let probeReady: Bool
                if case .ready = probeState { probeReady = true } else { probeReady = false }
                let state = isConnected ? (probeReady ? "已接入" : "已接入（探针异常）") : piPending ? "旧版待升级" : discovered.contains(a) ? "可接入" : found.contains(a) ? "已忽略" : "未检测到"
                row = sub.addItem(withTitle: a.name + "　" + state, action: nil, keyEquivalent: "")
            }
            row.image = agentLogo(a.rawValue)?.copy() as? NSImage
            row.image?.size = NSSize(width: 16, height: 16)
            row.image?.isTemplate = !isOfficialColorLogo(a)
            let actions = NSMenu(); row.submenu = actions
            func action(_ title: String, _ selector: Selector) {
                let i = actions.addItem(withTitle: title, action: selector, keyEquivalent: "")
                i.representedObject = a.rawValue; i.target = self
            }
            if a.isExternalPlugin {
                action("查看独立插件安装说明…", #selector(showExternalInfo))
                if a == .doubao || a == .workbuddy { action("安装/修复原生探针…", #selector(repairProbe)) }
                continue
            }
            if managed { action(upgradePi ? "移除旧版扩展…" : "断开接入…", #selector(selectConnect)) }
            else if !isConnected { action(piPending ? "处理旧版扩展…" : "一键接入…", #selector(selectConnect)) }
            else { actions.addItem(withTitle: "非本次安装，保留配置", action: nil, keyEquivalent: "") }
            if isConnected {
                if case .ready = probeState {} else { action("安装/修复原生探针…", #selector(repairProbe)) }
            }
            if !isConnected { action(prefs.bool(forKey: "ignored." + a.rawValue) ? "恢复提醒" : "忽略", #selector(ignore)) }
        }
        sub.addItem(.separator())
        let probeStateItem = sub.addItem(withTitle: "原生探针：" + probeSummary(probeState), action: nil, keyEquivalent: "")
        probeStateItem.isEnabled = false
        let repair = sub.addItem(withTitle: "安装/修复原生探针…", action: #selector(repairProbe), keyEquivalent: "")
        repair.target = self
        let remove = sub.addItem(withTitle: "移除原生探针…", action: #selector(removeProbe), keyEquivalent: "")
        remove.target = self
    }

    @objc func ignore(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let agent = Agent(rawValue: id) else { return }
        let key = "ignored." + id
        let ignored = !prefs.bool(forKey: key)
        prefs.set(ignored, forKey: key)
        if ignored { cancelSnapshot() } else { requestSnapshot() }
        discovered.remove(agent); discover([agent])
    }

    @MainActor
    func presentInstallGuidance(_ guide: InstallGuidance) {
        let alert = NSAlert()
        alert.messageText = guide.title
        alert.informativeText = guide.message
        alert.addButton(withTitle: guide.openApplicationsTitle)
        alert.addButton(withTitle: guide.openPrivacyTitle)
        alert.addButton(withTitle: guide.exitTitle)
        // macOS 14 cooperative activation may ignore ignoringOtherApps; use the
        // modern activation plus a floating, explicitly ordered modal window.
        NSApp.activate()
        alert.window.level = .floating
        alert.window.orderFrontRegardless()
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            openApplicationsFolder(nil)
        case .alertSecondButtonReturn:
            if !openPrivacySecurity() { showPrivacySecurityFallback() }
        default:
            break
        }
        NSApp.terminate(nil)
    }

    @discardableResult
    func openPrivacySecurity() -> Bool {
        for link in [InstallGuide.privacySecurityLink, InstallGuide.legacyPrivacySecurityLink] {
            if let url = URL(string: link), NSWorkspace.shared.open(url) { return true }
        }
        return false
    }

    private func showPrivacySecurityFallback() {
        let alert = NSAlert()
        alert.messageText = "请手动打开“\(InstallGuide.manualPrivacyPath)”"
        alert.informativeText = "在“安全性”区域找到关于 Agent Island 的拦截提示，确认来源可信后点“仍要打开”；本应用不会自动绕过 Gatekeeper。"
        NSApp.activate()
        alert.window.level = .floating
        alert.window.orderFrontRegardless()
        alert.runModal()
    }

    @objc func openApplicationsFolder(_ sender: Any?) {
        NSWorkspace.shared.open(URL(fileURLWithPath: InstallGuide.applicationsPath, isDirectory: true))
    }

    @objc func openPrivacySecuritySettings(_ sender: Any?) {
        if !openPrivacySecurity() { showPrivacySecurityFallback() }
    }

    private func probeFailure(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }

    @objc func showExternalInfo(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let agent = Agent(rawValue: id) else { return }
        let alert = NSAlert()
        let zip: String
        switch agent {
        case .dsh: zip = "dsh-agent-island.zip"
        case .doubao: zip = "doubao-agent-island.zip"
        case .workbuddy: zip = "workbuddy-agent-island.zip"
        default: return
        }
        alert.messageText = "\(agent.name) 使用独立外置插件包"
        if agent == .dsh {
            alert.informativeText = "DSH 插件已改为单独下载的 \(zip)，不再随主应用分发。插件直接连接本机 Socket（~/.notch-island/run/island.sock），不需要原生探针。\n\n请解压后按包内 INSTALL.md，在 DSH 桌面插件管理器选择本地插件目录并完成确认/授权，再重启 DSH。插件支持 DSH 0.3.x/0.4.x（版本 1.1.0，区别旧 1.0.0）。\n\nAgent Island 不检测 DSH 版本、不导出插件、不直接改写 DSH 配置，也不会删除任何旧导出目录、未知文件或用户备份。"
        } else {
            let action = agent == .doubao ? "在豆包工作客户端 插件·技能·伙伴 → 插件 → 添加/上传插件 中上传个人 ZIP 并按界面提示授权启用" : "在 WorkBuddy 插件页面添加本地插件市场并安装启用 agent-island，或按包内说明使用 WorkBuddy Code CLI 命令"
            alert.informativeText = "\(agent.name) 插件已改为单独下载的 \(zip)，不再随主应用分发。请先把 Agent Island 放到“应用程序”并保持运行；如未安装原生探针，可在“管理 Agent → 原生探针”中按需确认安装/修复（即使只使用本插件也可用）。\n\n然后解压插件包，按包内 INSTALL.md \(action)，由你本人完成宿主内授权。\n\nAgent Island 不检测 \(agent.name) 版本、不导出/压缩/校验插件、不会上传账号，也不会删除旧导出目录、未知文件或用户备份。"
        }
        alert.addButton(withTitle: "关闭")
        alert.runModal()
    }

    @MainActor @objc func repairProbe(_ sender: Any?) {
        let appURL = Bundle.main.bundleURL
        let probe = Probe(root: registry.root)
        switch probe.inspect(app: appURL) {
        case .ready:
            let done = NSAlert()
            done.messageText = "原生探针已就绪"
            done.informativeText = "路径：\(probe.link.path)\n无需终端或开发工具。"
            done.runModal()
        case .missing:
            let confirm = NSAlert()
            confirm.messageText = "安装原生探针？"
            confirm.informativeText = "将创建原生探针 \(probe.link.path)（指向当前应用包内 helper）。\n不会改写任何宿主配置；豆包工作/WorkBuddy 外置插件与已接入的普通 Agent 依赖该探针把状态发送到本机 Socket。"
            confirm.addButton(withTitle: "确认安装"); confirm.addButton(withTitle: "取消")
            guard confirm.runModal() == .alertFirstButtonReturn else { return }
            do {
                _ = try probe.ensure(app: appURL)
                let done = NSAlert()
                done.messageText = "原生探针已安装"
                done.informativeText = "路径：\(probe.link.path)\n未改写宿主配置。"
                done.runModal()
            } catch { NSAlert(error: error).runModal() }
        case .wrongLocation(let message), .damaged(let message), .conflict(let message):
            probeFailure("无法安装/修复原生探针", message)
        }
    }

    @MainActor @objc func removeProbe(_ sender: Any?) {
        let appURL = Bundle.main.bundleURL
        let confirm = NSAlert()
        confirm.messageText = "移除原生探针？"
        confirm.informativeText = "豆包工作/WorkBuddy 外置插件与仍接入的普通 Agent 依赖原生探针 \(Probe(root: registry.root).link.path)。移除后它们将无法上报，直到重新安装。\n\n仅移除指向当前应用的探针链接，不会删除未知文件、宿主配置、旧导出目录或备份。"
        confirm.addButton(withTitle: "确认移除"); confirm.addButton(withTitle: "取消")
        guard confirm.runModal() == .alertFirstButtonReturn else { return }
        let removed = Probe(root: registry.root).removeIfOwned(app: appURL)
        let done = NSAlert()
        done.messageText = removed ? "原生探针已移除" : "未移除原生探针"
        done.informativeText = removed ? "已清理指向当前应用的探针链接；其他文件、配置与备份未改动。" : "探针不存在，或该路径并非指向当前应用的链接，未改动任何文件。"
        done.runModal()
    }

    @MainActor
    private func performConnect(_ agent: Agent, managed: Bool, appURL: URL, probe: Probe) {
        let alreadyConnected = registry.connected(agent)
        let upgradingPi = agent == .pi && managed && registry.piUpgradePending()
        if managed {
            let alert = NSAlert()
            alert.messageText = upgradingPi ? "移除旧版 Pi 扩展？" : "断开 " + agent.name + "？"
            alert.informativeText = "配置：\(registry.config(agent).path)\n已有配置先备份为 .bak-agent-island。审批仍在原应用处理。"
            if upgradingPi {
                alert.informativeText += "\n当前 Pi 扩展与新版应用不一致，不会自动覆盖或改写。确认后若为托管旧版会移除并提示重新接入；若文件已被手动修改则拒绝删除并提示先备份、手动移走；备份保留。"
            }
            alert.informativeText += "\n断开后不会自动删除共享原生探针（豆包工作/WorkBuddy 外置插件可能仍依赖它）；如需清理请使用“移除原生探针…”。"
            alert.addButton(withTitle: "确认"); alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            do {
                try registry.detach(agent)
                cancelSnapshot()
                prefs.set(true, forKey: "ignored." + agent.rawValue)
                discovered.remove(agent); discover([])
                let result = NSAlert()
                if upgradingPi {
                    result.messageText = "已移除旧版 Pi 扩展"
                    result.informativeText = "请再次点击“一键接入…”安装新版。原配置与备份保留；手动修改的文件不会被删除。"
                } else {
                    result.messageText = "已断开 " + agent.name
                    result.informativeText = "原配置已恢复或保留当前内容，备份保留。共享原生探针保留；如确认没有外置插件或已接入 Agent 需要，可在“管理 Agent → 移除原生探针…”中手动清理。"
                }
                result.runModal()
            } catch { NSAlert(error: error).runModal() }
            return
        }
        if alreadyConnected {
            switch probe.inspect(app: appURL) {
            case .ready:
                let skip = NSAlert()
                skip.messageText = agent.name + " 已接入最新版，跳过"
                skip.informativeText = "无需修改配置。如需恢复可在菜单中“断开接入…”，原配置备份保留。"
                skip.runModal()
            case .missing:
                let fix = NSAlert()
                fix.messageText = agent.name + " 已接入，但原生探针缺失"
                fix.informativeText = "将安装原生探针到 \(probe.link.path)（指向当前应用包内 helper），不会改写宿主配置。"
                fix.addButton(withTitle: "安装探针"); fix.addButton(withTitle: "取消")
                guard fix.runModal() == .alertFirstButtonReturn else { return }
                do {
                    _ = try probe.ensure(app: appURL)
                    let done = NSAlert()
                    done.messageText = "原生探针已安装"
                    done.informativeText = "路径：\(probe.link.path)\n无需终端或开发工具；宿主配置未改写。"
                    done.runModal()
                } catch { NSAlert(error: error).runModal() }
            case .wrongLocation(let message), .damaged(let message), .conflict(let message):
                probeFailure("无法处理原生探针", message)
            }
            return
        }
        if agent == .pi && registry.piUpgradePending() {
            let hint = NSAlert()
            hint.messageText = "检测到已有 Pi 扩展，未自动覆盖"
            hint.informativeText = "请先自行备份当前文件到新的备份路径（不要覆盖已有备份），再手动移走或删除：\n\(registry.config(.pi).path)\n如有旧安装收据，先执行 ./install.sh disconnect pi 清理旧收据，然后再次点击“一键接入…”安装新版。不会改写旧扩展或覆盖备份。"
            hint.runModal()
            return
        }
        var installProbe = false
        switch probe.inspect(app: appURL) {
        case .ready: break
        case .missing: installProbe = true
        case .wrongLocation(let message), .damaged(let message), .conflict(let message):
            probeFailure("无法接入 \(agent.name)：请先处理原生探针", message)
            return
        }
        let alert = NSAlert()
        alert.messageText = "接入 " + agent.name + "？"
        alert.informativeText = "配置：\(registry.config(agent).path)\n已有配置先备份为 .bak-agent-island。审批仍在原应用处理。"
        if agent == .antigravity {
            alert.informativeText += "\n全局 Hook 也适用于 CLI 和 IDE。探针无决策输出，严格校验输出的宿主版本可能报告 Hook 错误。"
        } else if agent == .codex {
            alert.informativeText += "\n接入后需在 Codex CLI 执行 /hooks，或在 ChatGPT/Codex 桌面端打开 设置 > Hooks，允许 agent-island 的 Hook，Codex 才会运行它。"
        }
        if installProbe {
            alert.informativeText += "\n将同时安装原生探针到 ~/.notch-island/bin/notch-island-hook（指向当前应用包内 helper），无需终端或开发工具。"
        }
        alert.addButton(withTitle: "确认"); alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try registry.attach(agent, appURL: appURL)
            cancelSnapshot()
            prefs.set(false, forKey: "ignored." + agent.rawValue)
            discovered.remove(agent); discover([])
            requestSnapshot()
            let result = NSAlert()
            result.messageText = "已接入 " + agent.name
            result.informativeText = "恢复方式：在菜单中“断开接入…”，原配置备份保留。"
            if installProbe { result.informativeText += "\n原生探针已安装到 ~/.notch-island/bin/notch-island-hook。" }
            if agent == .codex {
                result.informativeText += "\n下一步：在 Codex CLI 执行 /hooks，或在 ChatGPT/Codex 桌面端打开 设置 > Hooks，允许 agent-island 的 Hook，然后重启 Codex。"
            }
            result.runModal()
        } catch { NSAlert(error: error).runModal() }
    }

    @objc func selectConnect(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let agent = Agent(rawValue: id) else { return }
        if agent.isExternalPlugin {
            showExternalInfo(sender)
            return
        }
        let managed = FileManager.default.fileExists(atPath: registry.receipt(agent).path)
        performConnect(agent, managed: managed, appURL: Bundle.main.bundleURL, probe: Probe(root: registry.root))
    }
}
