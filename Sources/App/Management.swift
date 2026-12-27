import AppKit
import Shared

@MainActor
extension AppDelegate {
    func discover(_ agents: [Agent], connected: [Agent: Bool]? = nil) {
        for a in agents where !prefs.bool(forKey: "ignored." + a.rawValue) && !(connected?[a] ?? registry.connected(a)) {
            discovered.insert(a)
        }
        item.button?.toolTip = discovered.isEmpty ? "Agent Island" : "发现可接入的 Agent：" + discovered.map(\.name).sorted().joined(separator: "、")
        item.button?.image = NSImage(systemSymbolName: discovered.isEmpty ? "capsule" : "capsule.fill", accessibilityDescription: item.button?.toolTip)
    }

    func management(_ menu: NSMenu) {
        let found = Agent.allCases.filter { a in
            registry.installed(a) || a.bundleIDs.contains { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
        }
        discovered.removeAll()
        let connected = Dictionary(uniqueKeysWithValues: Agent.allCases.map { ($0, registry.connected($0)) })
        discover(found, connected: connected)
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
            if a == .dsh { action("备份并打开插件位置…", #selector(connect)) }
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

    @objc func connect(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let agent = Agent(rawValue: id) else { return }
        let remove = FileManager.default.fileExists(atPath: registry.receipt(agent).path)
        let upgradingPi = agent == .pi && remove && registry.piUpgradePending()
        if !remove && agent != .dsh && registry.connected(agent) {
            let skip = NSAlert()
            skip.messageText = agent.name + " 已接入最新版，跳过"
            skip.informativeText = "无需修改配置。如需恢复可执行 ./install.sh disconnect \(id)，原配置备份保留。"
            skip.runModal()
            return
        }
        if agent == .pi && !remove && registry.piUpgradePending() {
            let hint = NSAlert()
            hint.messageText = "检测到已有 Pi 扩展，未自动覆盖"
            hint.informativeText = "请先自行备份当前文件到新的备份路径（不要覆盖已有备份），再手动移走或删除：\n\(registry.config(.pi).path)\n然后再次点击“一键接入…”安装新版。不会改写旧扩展或覆盖备份。"
            hint.runModal()
            return
        }
        let alert = NSAlert()
        alert.messageText = upgradingPi ? "移除旧版 Pi 扩展？" : (remove ? "断开 " : "接入 ") + agent.name + "？"
        alert.informativeText = "配置：\(registry.config(agent).path)\n已有配置先备份为 .bak-agent-island。审批仍在原应用处理。"
        if agent == .dsh {
            alert.messageText = "备份并定位 DSH 插件？"
            alert.informativeText = "备份 desktop 配置后，在 DSH 插件管理器中添加所选目录，或移除 dsh-agent-island。不会直接写入 DSH 配置。"
        } else if upgradingPi {
            alert.informativeText += "\n当前 Pi 扩展与新版应用不一致，不会自动覆盖或改写。确认后若为托管旧版会移除并提示重新接入；若文件已被手动修改则拒绝删除并提示先备份、手动移走；备份保留。"
        } else if agent == .antigravity && !remove {
            alert.informativeText += "\n全局 Hook 也适用于 CLI 和 IDE。探针无决策输出，严格校验输出的宿主版本可能报告 Hook 错误。"
        } else if agent == .codex && !remove {
            alert.informativeText += "\n接入后需在 Codex CLI 执行 /hooks，或在 ChatGPT/Codex 桌面端打开 设置 > Hooks，允许 agent-island 的 Hook，Codex 才会运行它。"
        }
        alert.addButton(withTitle: "确认"); alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            if agent == .dsh {
                NSWorkspace.shared.activateFileViewerSelecting([try registry.prepareDSH()])
            } else {
                guard remove || FileManager.default.isExecutableFile(atPath: islandDir + "/bin/notch-island-hook") else { throw SetupError("请先运行 ./install.sh 安装原生探针") }
                try registry.change(agent, remove: remove)
                prefs.set(remove, forKey: "ignored." + id)
                discovered.remove(agent); discover([])
                let result = NSAlert()
                if upgradingPi {
                    result.messageText = "已移除旧版 Pi 扩展"
                    result.informativeText = "请再次点击“一键接入…”安装新版。原配置与备份保留；手动修改的文件不会被删除。"
                } else if remove {
                    result.messageText = "已断开 " + agent.name
                    result.informativeText = "原配置已恢复或保留当前内容，备份保留。如需重新接入可再次确认。"
                } else {
                    result.messageText = "已接入 " + agent.name
                    result.informativeText = "恢复方式：在菜单断开或执行 ./install.sh disconnect \(id)；原配置备份保留。"
                }
                result.runModal()
            }
        } catch { NSAlert(error: error).runModal() }
    }
}
