import AppKit
import Shared

@MainActor
extension AppDelegate {
    func discover(_ agents: [Agent], connected: [Agent: Bool]? = nil) {
        for a in agents where !prefs.bool(forKey: "ignored." + a.rawValue) && !(connected?[a] ?? registry.connected(a)) {
            if PluginHost(agent: a) != nil && !registry.installed(a) { continue }
            discovered.insert(a)
        }
        item.button?.toolTip = discovered.isEmpty ? "Agent Island：点击打开设置与接入 Agent" : "发现可接入的 Agent：" + discovered.map(\.name).sorted().joined(separator: "、")
        item.button?.image = NSImage(systemSymbolName: discovered.isEmpty ? "capsule" : "capsule.fill", accessibilityDescription: item.button?.toolTip)
    }

    func management(_ menu: NSMenu) {
        let appURL = Bundle.main.bundleURL
        let probe = Probe(root: registry.root)
        if case .wrongLocation = probe.inspect(app: appURL) {
            let warning = menu.addItem(withTitle: "安装位置需调整：请将 Agent Island 拖到“应用程序”文件夹后重新打开", action: nil, keyEquivalent: "")
            warning.isEnabled = false
            let openApps = menu.addItem(withTitle: "打开“应用程序”文件夹…", action: #selector(openApplicationsFolder(_:)), keyEquivalent: "")
            openApps.target = self
            let openPrivacy = menu.addItem(withTitle: "打开“隐私与安全性”…", action: #selector(openPrivacySecuritySettings(_:)), keyEquivalent: "")
            openPrivacy.target = self
            menu.addItem(.separator())
        }
        let found = Agent.allCases.filter { a in
            registry.installed(a) || (PluginHost(agent: a) == nil && a.bundleIDs.contains { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil })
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
            let state = isConnected ? "已接入" : piPending ? "旧版待升级" : discovered.contains(a) ? "可接入" : found.contains(a) ? "已忽略" : "未检测到"
            let row = sub.addItem(withTitle: a.name + "　" + state, action: nil, keyEquivalent: "")
            row.image = agentLogo(a.rawValue)?.copy() as? NSImage
            row.image?.size = NSSize(width: 16, height: 16)
            let actions = NSMenu(); row.submenu = actions
            func action(_ title: String, _ selector: Selector) {
                let i = actions.addItem(withTitle: title, action: selector, keyEquivalent: "")
                i.representedObject = a.rawValue; i.target = self
            }
            if a == .dsh { action("安装/更新 DSH 插件…", #selector(connect)) }
            else if PluginHost(agent: a) != nil { action("准备\(a.name)插件…", #selector(connect)) }
            else if managed { action(upgradePi ? "移除旧版扩展…" : "断开接入…", #selector(connect)) }
            else if !isConnected { action(piPending ? "处理旧版扩展…" : "一键接入…", #selector(connect)) }
            else { actions.addItem(withTitle: "非本次安装，保留配置", action: nil, keyEquivalent: "") }
            if !isConnected { action(prefs.bool(forKey: "ignored." + a.rawValue) ? "恢复提醒" : "忽略", #selector(ignore)) }
        }
    }

    @objc func ignore(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let agent = Agent(rawValue: id) else { return }
        let key = "ignored." + id
        prefs.set(!prefs.bool(forKey: key), forKey: key)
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

    @MainActor
    private func connectDSH() {
        let appURL = Bundle.main.bundleURL
        let dshApp = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.deepseek.dsh")
        let plan: DSHPlan
        do {
            plan = try DSHPlugin.plan(root: registry.root, resources: registry.resources, appURL: appURL, dshAppURL: dshApp)
        } catch {
            let alert = NSAlert()
            alert.messageText = "无法准备 DSH 插件"
            alert.informativeText = error.localizedDescription + "\n\n恢复：未备份或修改任何 DSH 配置，也未安装插件。请先把 Agent Island 放到“应用程序”（/Applications 或 ~/Applications）并从那里重新打开，或重新获取完整的应用包后重试。"
            alert.runModal()
            return
        }
        if case .notInstalled = plan.state {
            presentDSHResult(plan: plan, backup: nil, title: "未检测到 DSH：未备份或修改配置",
                             lead: "未检测到 DSH 桌面应用或配置。请先安装 DSH 桌面版；随包插件目录可先定位或复制，但应用不会创建 DSH 配置，也不代表安装完成。")
            return
        }
        let confirm = NSAlert()
        switch plan.state {
        case .fresh(let version):
            confirm.messageText = "准备在 DSH 中安装 dsh-agent-island \(version)？"
            confirm.informativeText = "应用不会直接写入或改写 DSH 配置。\n配置：\(plan.configPath)\n插件目录：\(plan.pluginPath)\n确认后仅备份现有 DSH 配置（如存在，已有备份不覆盖），再显示插件位置和 DSH 桌面插件管理器步骤；你仍需在 DSH 中确认，当前不代表安装完成。"
        case .existing:
            confirm.messageText = "检测到已有 dsh-agent-island，未自动覆盖或更新"
            confirm.informativeText = "状态：\(plan.stateDescription)\n配置：\(plan.configPath)\n插件目录：\(plan.pluginPath)\n确认后仅备份现有 DSH 配置（已有备份不覆盖），并显示更新步骤；应用不会直接改写 DSH 配置，也不代表更新完成。"
        default:
            break
        }
        confirm.addButton(withTitle: "确认并备份")
        confirm.addButton(withTitle: "取消")
        guard confirm.runModal() == .alertFirstButtonReturn else { return }
        do {
            let backup = try registry.backupDSH()
            presentDSHResult(plan: plan, backup: backup, title: plan.stateDescription,
                             lead: "已备份现有 DSH 配置并定位随包插件（尚未在 DSH 中确认，不代表安装完成）。")
        } catch {
            let fail = NSAlert()
            fail.messageText = "DSH 配置备份失败"
            fail.informativeText = "未修改 DSH 宿主配置，也未安装插件：\(error.localizedDescription)\n恢复：检查 DSH 配置目录权限与文件类型后重试；已有备份保留。"
            fail.runModal()
        }
    }

    @MainActor
    private func presentDSHResult(plan: DSHPlan, backup: DSHBackup?, title: String, lead: String) {
        let pluginURL = URL(fileURLWithPath: plan.pluginPath)
        let dshApp = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.deepseek.dsh")
        var notice = ""
        while true {
            let alert = NSAlert()
            alert.messageText = title
            var text = (notice.isEmpty ? "" : notice + "\n\n") + lead
            text += "\n\n状态：\(plan.stateDescription)\n插件目录：\n\(plan.pluginPath)"
            if let backup { text += "\n配置备份：\(backup.summary)" }
            text += "\n\n" + plan.installSteps
            alert.informativeText = text
            alert.addButton(withTitle: "在 Finder 中显示插件")
            alert.addButton(withTitle: "复制插件路径")
            if dshApp != nil { alert.addButton(withTitle: "打开 DSH") }
            alert.addButton(withTitle: "关闭")
            NSApp.activate()
            alert.window.level = .floating
            alert.window.orderFrontRegardless()
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                NSWorkspace.shared.activateFileViewerSelecting([pluginURL])
                notice = "已在 Finder 中显示并选中插件目录。"
            case .alertSecondButtonReturn:
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(plan.pluginPath, forType: .string)
                notice = "已复制完整插件目录路径到剪贴板。"
            case .alertThirdButtonReturn where dshApp != nil:
                if let dshApp { NSWorkspace.shared.open(dshApp) }
                notice = "已尝试打开 DSH 桌面端；请在插件管理器中选择本地插件目录并确认。"
            default:
                return
            }
        }
    }

    @MainActor
    private func connectPlugin(_ host: PluginHost) {
        let appURL = Bundle.main.bundleURL
        let plan: PluginPlan
        do {
            plan = try PluginIntegration.plan(root: registry.root, resources: registry.resources, appURL: appURL, host: host)
        } catch {
            let alert = NSAlert()
            alert.messageText = "无法准备 \(host.displayName) 插件"
            alert.informativeText = error.localizedDescription + "\n\n恢复：未导出或修改任何宿主配置，也未写入导出包。请先把 Agent Island 放到“应用程序”（/Applications 或 ~/Applications）并从那里重新打开，或重新获取完整的应用包后重试。"
            alert.runModal()
            return
        }
        if case .notInstalled = plan.state {
            let alert = NSAlert()
            alert.messageText = "未检测到 \(host.displayName)：未导出或修改配置"
            alert.informativeText = plan.stateDescription + "\n\n随包插件目录：\n" + plan.integrationPath + "\n\n" + plan.installSteps
            alert.addButton(withTitle: "关闭")
            alert.runModal()
            return
        }
        let probe = Probe(root: registry.root)
        var installProbe = false
        switch probe.inspect(app: appURL) {
        case .ready: break
        case .missing: installProbe = true
        case .wrongLocation(let message), .damaged(let message), .conflict(let message):
            probeFailure("无法准备 \(host.displayName) 插件：请先处理原生探针", message)
            return
        }
        let confirm = NSAlert()
        confirm.messageText = "准备 \(host.displayName) 插件包？"
        var text = "配置预览：\n" + plan.preview
        text += "\n\n随包插件目录：\(plan.integrationPath)"
        if let market = plan.marketplacePath { text += "\n本地插件市场：\(market)" }
        text += "\n导出目录：\(plan.exportDirectory)\n导出 ZIP：\(plan.zipPath)"
        text += "\n\n状态：\(plan.stateDescription)"
        if installProbe {
            text += "\n\n将同时安装原生探针到 ~/.notch-island/bin/notch-island-hook（指向当前应用包内 helper），插件依赖该探针把事件发送到本机 Socket。"
        }
        text += "\n\n确认后仅校验随包插件、按需安装原生探针、备份旧导出包并生成新的导出目录与 ZIP；不会直接写入或改写 \(host.displayName) 宿主配置，不会登录或上传账号，也不会自动安装插件。你仍需在宿主插件管理中手动安装并启用；完成宿主内确认前不代表已接入。"
        confirm.informativeText = text
        confirm.addButton(withTitle: "确认导出")
        confirm.addButton(withTitle: "取消")
        guard confirm.runModal() == .alertFirstButtonReturn else { return }
        do {
            let createdProbe = try probe.ensure(app: appURL)
            do {
                let result = try PluginIntegration.export(root: registry.root, resources: registry.resources, appURL: appURL, host: host)
                presentPluginResult(host: host, result: result, probeCreated: createdProbe)
            } catch {
                if createdProbe { _ = probe.removeIfOwned(app: appURL) }
                throw error
            }
        } catch {
            let fail = NSAlert()
            fail.messageText = "\(host.displayName) 插件导出失败"
            fail.informativeText = "未修改宿主配置：\(error.localizedDescription)\n恢复：检查导出目录权限与文件类型后重试；已有导出备份保留；失败时已回滚新建探针。"
            fail.runModal()
        }
    }

    @MainActor
    private func presentPluginResult(host: PluginHost, result: PluginExportResult, probeCreated: Bool = false) {
        let target = URL(fileURLWithPath: result.marketplacePath ?? result.pluginPath)
        let hostApp = PluginIntegration.hostAppURL(root: registry.root, host: host)
        var notice = ""
        while true {
            let alert = NSAlert()
            alert.messageText = "已准备 \(host.displayName) 插件包（尚未在宿主确认）"
            var text = (notice.isEmpty ? "" : notice + "\n\n")
            text += "状态：已导出 agent-island \(result.version)（仍需在 \(host.displayName) 插件管理中确认；不代表已接入）\n"
            text += "插件目录：\n\(result.pluginPath)\n"
            if let market = result.marketplacePath { text += "本地插件市场：\n\(market)\n" }
            text += "插件 ZIP：\n\(result.zipPath)\n"
            text += "备份：\(result.backupSummary)\n"
            if probeCreated { text += "原生探针：已安装到 ~/.notch-island/bin/notch-island-hook\n" }
            text += "\n" + result.preview + "\n\n" + result.steps
            alert.informativeText = text
            alert.addButton(withTitle: "在 Finder 中显示")
            alert.addButton(withTitle: "复制 ZIP 路径")
            alert.addButton(withTitle: "复制插件路径")
            if hostApp != nil { alert.addButton(withTitle: "打开 \(host.displayName)") }
            alert.addButton(withTitle: "关闭")
            NSApp.activate()
            alert.window.level = .floating
            alert.window.orderFrontRegardless()
            let response = alert.runModal()
            switch response {
            case .alertFirstButtonReturn:
                NSWorkspace.shared.activateFileViewerSelecting([target])
                notice = "已在 Finder 中显示并选中导出的插件目录。"
            case .alertSecondButtonReturn:
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(result.zipPath, forType: .string)
                notice = "已复制插件 ZIP 完整路径到剪贴板。"
            case .alertThirdButtonReturn:
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(result.pluginPath, forType: .string)
                notice = "已复制插件目录完整路径到剪贴板。"
            default:
                if hostApp != nil, response.rawValue == NSApplication.ModalResponse.alertThirdButtonReturn.rawValue + 1 {
                    if let hostApp { NSWorkspace.shared.open(hostApp) }
                    notice = "已尝试打开 \(host.displayName)；请在插件管理中安装并启用 agent-island。"
                } else {
                    return
                }
            }
        }
    }

    @objc func connect(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let agent = Agent(rawValue: id) else { return }
        if agent == .dsh {
            connectDSH()
            return
        }
        if let host = PluginHost(agent: agent) {
            connectPlugin(host)
            return
        }
        let fm = FileManager.default
        let appURL = Bundle.main.bundleURL
        let probe = Probe(root: registry.root)
        let remove = fm.fileExists(atPath: registry.receipt(agent).path)
        let upgradingPi = agent == .pi && remove && registry.piUpgradePending()
        let alreadyConnected = registry.connected(agent)

        // Already connected: do not rewrite host config, but still allow repairing a missing
        // probe after explicit confirmation, and never claim success for a damaged/conflicting probe.
        if !remove && alreadyConnected {
            switch probe.inspect(app: appURL) {
            case .ready:
                let skip = NSAlert()
                skip.messageText = agent.name + " 已接入最新版，跳过"
                skip.informativeText = "无需修改配置。如需恢复可在菜单中“断开接入…”，原配置备份保留。"
                skip.runModal()
                return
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
                    done.informativeText = "路径：\(probe.link.path)\n无需终端或开发工具。"
                    done.runModal()
                } catch { NSAlert(error: error).runModal() }
                return
            case .wrongLocation(let message), .damaged(let message), .conflict(let message):
                probeFailure("无法处理原生探针", message)
                return
            }
        }

        if agent == .pi && !remove && !alreadyConnected && registry.piUpgradePending() {
            let hint = NSAlert()
            hint.messageText = "检测到已有 Pi 扩展，未自动覆盖"
            hint.informativeText = "请先自行备份当前文件到新的备份路径（不要覆盖已有备份），再手动移走或删除：\n\(registry.config(.pi).path)\n然后再次点击“一键接入…”安装新版。不会改写旧扩展或覆盖备份。"
            hint.runModal()
            return
        }

        var installProbe = false
        if !remove {
            switch probe.inspect(app: appURL) {
            case .ready: break
            case .missing: installProbe = true
            case .wrongLocation(let message), .damaged(let message), .conflict(let message):
                probeFailure("无法接入 \(agent.name)：请先处理原生探针", message)
                return
            }
        }

        let alert = NSAlert()
        alert.messageText = upgradingPi ? "移除旧版 Pi 扩展？" : (remove ? "断开 " : "接入 ") + agent.name + "？"
        alert.informativeText = "配置：\(registry.config(agent).path)\n已有配置先备份为 .bak-agent-island。审批仍在原应用处理。"
        if upgradingPi {
            alert.informativeText += "\n当前 Pi 扩展与新版应用不一致，不会自动覆盖或改写。确认后若为托管旧版会移除并提示重新接入；若文件已被手动修改则拒绝删除并提示先备份、手动移走；备份保留。"
        } else if agent == .antigravity && !remove {
            alert.informativeText += "\n全局 Hook 也适用于 CLI 和 IDE。探针无决策输出，严格校验输出的宿主版本可能报告 Hook 错误。"
        } else if agent == .codex && !remove {
            alert.informativeText += "\n接入后需在 Codex CLI 执行 /hooks，或在 ChatGPT/Codex 桌面端打开 设置 > Hooks，允许 agent-island 的 Hook，Codex 才会运行它。"
        }
        if installProbe {
            alert.informativeText += "\n将同时安装原生探针到 ~/.notch-island/bin/notch-island-hook（指向当前应用包内 helper），无需终端或开发工具。"
        }
        alert.addButton(withTitle: "确认"); alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            var probeRemoved = false
            if remove { probeRemoved = try registry.detach(agent, appURL: appURL) }
            else { try registry.attach(agent, appURL: appURL) }
            prefs.set(remove, forKey: "ignored." + id)
            discovered.remove(agent); discover([])
            let result = NSAlert()
            if upgradingPi {
                result.messageText = "已移除旧版 Pi 扩展"
                result.informativeText = "请再次点击“一键接入…”安装新版。原配置与备份保留；手动修改的文件不会被删除。"
            } else if remove {
                result.messageText = "已断开 " + agent.name
                if registry.hasAnyConnection() {
                    result.informativeText = "原配置已恢复或保留当前内容，备份保留；其他 Agent 仍保持接入，探针保留。"
                } else if probeRemoved {
                    result.informativeText = "原配置已恢复或保留当前内容，备份保留。已断开全部接入，可退出后安全移除 Agent Island.app；指向当前应用的探针链接已清理。"
                } else {
                    result.informativeText = "原配置已恢复或保留当前内容，备份保留。已断开全部接入，可退出后安全移除 Agent Island.app；现有探针链接不属于本次安装或未被改动，请按需自行备份移走。"
                }
            } else {
                result.messageText = "已接入 " + agent.name
                result.informativeText = "恢复方式：在菜单中“断开接入…”，原配置备份保留。"
                if installProbe { result.informativeText += "\n原生探针已安装到 ~/.notch-island/bin/notch-island-hook。" }
            }
            if agent == .codex && !remove && !upgradingPi {
                result.informativeText += "\n下一步：在 Codex CLI 执行 /hooks，或在 ChatGPT/Codex 桌面端打开 设置 > Hooks，允许 agent-island 的 Hook，然后重启 Codex。"
            }
            result.runModal()
        } catch { NSAlert(error: error).runModal() }
    }
}
