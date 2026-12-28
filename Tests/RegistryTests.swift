import Foundation
import CryptoKit
import Shared

func testRegistryPathBounds() throws {
    requireTempHome()
    let fm = FileManager.default
    let resources = URL(fileURLWithPath: fm.currentDirectoryPath)
    for (privatePath, plainPath) in [("/private/var/folders", "/var/folders"), ("/private/tmp", "/tmp")] {
        precondition(fm.fileExists(atPath: privatePath) && fm.fileExists(atPath: plainPath))
        let a = Registry.canonicalPath(privatePath + "/agent-island-missing/config")
        let b = Registry.canonicalPath(plainPath + "/agent-island-missing/config")
        check(a, b)
        precondition(a?.hasPrefix("/private/") == true)
    }
    func alternatePath(_ path: String) -> String? {
        if path.hasPrefix("/private/var/") || path.hasPrefix("/private/tmp/") { return String(path.dropFirst("/private".count)) }
        if path.hasPrefix("/var/") || path.hasPrefix("/tmp/") { return "/private" + path }
        return nil
    }
    let realRoot = home + "/registry-alias-real"
    let linkRoot = home + "/registry-alias-link"
    try fm.createDirectory(atPath: realRoot, withIntermediateDirectories: true)
    try fm.createSymbolicLink(atPath: linkRoot, withDestinationPath: realRoot)
    let linked = Registry(root: linkRoot, resources: resources)
    try linked.change(.claude, remove: false)
    check(linked.connected(.claude), true)
    precondition(fm.fileExists(atPath: realRoot + "/.claude/settings.json"))
    try linked.change(.claude, remove: true)
    precondition(!fm.fileExists(atPath: realRoot + "/.claude/settings.json"))
    if let aliasHome = alternatePath(home) {
        for (name, first, second) in [("private-first", home, aliasHome), ("var-first", aliasHome, home)] {
            let real = home + "/registry-alias-" + name
            let aliasPath = aliasHome + "/registry-alias-" + name
            try fm.createDirectory(atPath: real, withIntermediateDirectories: true)
            let firstRoot = first == home ? real : aliasPath
            let secondRoot = second == home ? real : aliasPath
            let a = Registry(root: firstRoot, resources: resources)
            try a.change(.codex, remove: false)
            check(a.connected(.codex), true)
            precondition(fm.fileExists(atPath: real + "/.codex/hooks.json"))
            let b = Registry(root: secondRoot, resources: resources)
            check(b.connected(.codex), true)
            try b.change(.codex, remove: true)
            precondition(!fm.fileExists(atPath: real + "/.codex/hooks.json"))
            check(a.connected(.codex), false)
        }
    }
    let bounded = home + "/registry-bounds"
    let outside = home + "/registry-outside"
    try fm.createDirectory(atPath: bounded, withIntermediateDirectories: true)
    try fm.createDirectory(atPath: outside, withIntermediateDirectories: true)
    try fm.createSymbolicLink(atPath: bounded + "/.claude", withDestinationPath: outside)
    let guarded = Registry(root: bounded, resources: resources)
    do { try guarded.change(.claude, remove: false); fatalError("external config symlink accepted") } catch {
        precondition(error.localizedDescription.contains("配置目录不在用户目录中"))
    }
    precondition(!fm.fileExists(atPath: outside + "/settings.json"))
    try fm.removeItem(atPath: bounded + "/.claude")
    try fm.createSymbolicLink(atPath: bounded + "/.notch-island", withDestinationPath: outside)
    do { try guarded.change(.claude, remove: false); fatalError("external receipt symlink accepted") } catch {
        precondition(error.localizedDescription.contains("配置目录不在用户目录中"))
    }
    precondition(!fm.fileExists(atPath: outside + "/install"))
    try fm.removeItem(atPath: bounded + "/.notch-island")
    try fm.createDirectory(atPath: bounded + "/.claude", withIntermediateDirectories: true)
    let target = outside + "/target.json"
    try Data("{}\n".utf8).write(to: URL(fileURLWithPath: target))
    try fm.createSymbolicLink(atPath: bounded + "/.claude/settings.json", withDestinationPath: target)
    do { try guarded.change(.claude, remove: false); fatalError("config file symlink accepted") } catch {
        precondition(error.localizedDescription.contains("拒绝覆盖链接"))
    }
    check(try Data(contentsOf: URL(fileURLWithPath: target)), Data("{}\n".utf8))
}

func testProbeAndAttach() throws {
    requireTempHome()
    let fm = FileManager.default
    let root = home + "/probe-root"
    try fm.createDirectory(atPath: root + "/Applications", withIntermediateDirectories: true)
    let app = try makeFakeIslandApp(root + "/Applications/Agent Island.app")
    let probe = Probe(root: root)
    let reg = Registry(root: root, resources: URL(fileURLWithPath: fm.currentDirectoryPath))
    check(probe.inspect(app: app), .missing)
    precondition(!fm.fileExists(atPath: probe.link.path))

    let downloads = try makeFakeIslandApp(root + "/Downloads/Agent Island.app", helper: "#!/bin/sh\n")
    do { try reg.attach(.claude, appURL: downloads); fatalError("wrong location accepted") } catch {
        precondition(error.localizedDescription.contains("应用程序"))
    }
    precondition(!fm.fileExists(atPath: reg.config(.claude).path))
    precondition(!fm.fileExists(atPath: probe.link.path))
    let translocated = try makeFakeIslandApp(root + "/AppTranslocation/ABC/Agent Island.app", helper: "#!/bin/sh\n")
    if case .wrongLocation(let message) = probe.inspect(app: translocated) {
        precondition(message.contains("AppTranslocation") || message.contains("临时"))
        precondition(message.contains("com.apple.quarantine"))
    } else { fatalError("AppTranslocation accepted") }

    check(probe.installIssue(app: downloads), .unstable(downloads.standardizedFileURL.path))
    check(probe.installIssue(app: translocated), .translocated)
    if let guide = probe.launchGuidance(app: translocated, isBundle: true, isTest: false) {
        precondition(guide.title.contains("临时隔离"))
        precondition(guide.message.contains("AppTranslocation"))
        precondition(guide.message.contains("com.apple.quarantine"))
        precondition(guide.message.contains("INSTALL.md"))
        precondition(guide.message.contains("/Applications"))
        precondition(guide.message.contains("~/Applications"))
        precondition(guide.message.contains("隐私与安全性"))
        precondition(guide.message.contains("仍要打开"))
        precondition(guide.message.contains("不会自动放行"))
        precondition(guide.openPrivacyTitle.contains("隐私与安全性"))
    } else { fatalError("missing install guidance") }
    if let guide = probe.launchGuidance(app: downloads, isBundle: true, isTest: false) {
        precondition(guide.title.contains("应用程序"))
        precondition(guide.message.contains("下载或临时目录"))
        precondition(guide.message.contains("/Applications"))
    } else { fatalError("missing download guidance") }
    precondition(probe.launchGuidance(app: translocated, isBundle: false, isTest: false) == nil)
    precondition(probe.launchGuidance(app: translocated, isBundle: true, isTest: true) == nil)
    precondition(probe.launchGuidance(app: app, isBundle: true, isTest: false) == nil)
    check(InstallGuide.privacySecurityLink, "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Security")
    precondition(InstallGuide.manualPrivacyPath.contains("隐私与安全性"))
    let tempApp = try makeFakeIslandApp(root + "/tmp/Agent Island.app", helper: "#!/bin/sh\n")
    if case .unstable = probe.installIssue(app: tempApp) {} else { fatalError("temporary path accepted") }

    check(try probe.ensure(app: app), true)
    check(probe.inspect(app: app), .ready)
    let expectedTarget = (Registry.canonicalPath(app.path) ?? app.path) + Probe.helperSuffix
    check(try fm.destinationOfSymbolicLink(atPath: probe.link.path), expectedTarget)
    check(try probe.ensure(app: app), false)
    try Data("#!/bin/sh\n# v2\n".utf8).write(to: URL(fileURLWithPath: expectedTarget))
    precondition(chmod(expectedTarget, 0o755) == 0)
    check(probe.inspect(app: app), .ready)
    check(try fm.destinationOfSymbolicLink(atPath: probe.link.path), expectedTarget)

    try fm.createDirectory(atPath: root + "/.claude", withIntermediateDirectories: true)
    let original = Data("{\"keep\":true}\n".utf8)
    let claude = reg.config(.claude)
    try original.write(to: claude)
    try reg.attach(.claude, appURL: app)
    precondition(reg.connected(.claude))
    check(try Data(contentsOf: URL(fileURLWithPath: claude.path + ".bak-agent-island")), original)
    try reg.detach(.claude)
    check(try Data(contentsOf: claude), original)
    // Disconnect keeps the shared probe (external Doubao/WorkBuddy plugins may depend on it).
    check(probe.inspect(app: app), .ready)
    precondition(fm.fileExists(atPath: probe.link.path))
    check(probe.removeIfOwned(app: app), true)

    try fm.createDirectory(atPath: probe.binDir, withIntermediateDirectories: true)
    let sentinel = Data("unknown hook file\n".utf8)
    try sentinel.write(to: URL(fileURLWithPath: probe.link.path))
    precondition(chmod(probe.link.path, 0o755) == 0)
    if case .conflict = probe.inspect(app: app) {} else { fatalError("unknown file accepted") }
    do { try reg.attach(.codex, appURL: app); fatalError("unknown file overwritten") } catch {}
    check(try Data(contentsOf: URL(fileURLWithPath: probe.link.path)), sentinel)
    precondition(!fm.fileExists(atPath: reg.config(.codex).path))

    try fm.removeItem(atPath: probe.link.path)
    let outside = root + "/outside-hook"
    try Data("outside\n".utf8).write(to: URL(fileURLWithPath: outside))
    try fm.createSymbolicLink(atPath: probe.link.path, withDestinationPath: outside)
    if case .conflict = probe.inspect(app: app) {} else { fatalError("external symlink accepted") }
    do { try reg.attach(.codex, appURL: app); fatalError("external symlink overwritten") } catch {}
    check(try fm.destinationOfSymbolicLink(atPath: probe.link.path), outside)
    check(probe.removeIfOwned(app: app), false)
    precondition(!fm.fileExists(atPath: reg.config(.codex).path))

    for literal in ["/tmp/agent-island-outside-hook", "/private/tmp/agent-island-outside-hook"] {
        try fm.removeItem(atPath: probe.link.path)
        try fm.createSymbolicLink(atPath: probe.link.path, withDestinationPath: literal)
        if case .conflict = probe.inspect(app: app) {} else { fatalError("external symlink accepted: \(literal)") }
        do { try reg.attach(.codex, appURL: app); fatalError("external symlink overwritten: \(literal)") } catch {}
        check(try fm.destinationOfSymbolicLink(atPath: probe.link.path), literal)
        check(probe.removeIfOwned(app: app), false)
        precondition(!fm.fileExists(atPath: reg.config(.codex).path))
    }

    for target in [root + "/AppTranslocation/OLD/Agent Island.app" + Probe.helperSuffix,
                   root + "/Applications/Missing.app" + Probe.helperSuffix,
                   "/tmp/Agent Island.app" + Probe.helperSuffix,
                   "/private/tmp/Agent Island.app" + Probe.helperSuffix] {
        try fm.removeItem(atPath: probe.link.path)
        try fm.createSymbolicLink(atPath: probe.link.path, withDestinationPath: target)
        if case .damaged = probe.inspect(app: app) {} else { fatalError("damaged link accepted: \(target)") }
        do { try reg.attach(.codex, appURL: app); fatalError("damaged link overwritten") } catch {}
        check(try fm.destinationOfSymbolicLink(atPath: probe.link.path), target)
        precondition(!fm.fileExists(atPath: reg.config(.codex).path))
    }

    let oldDownloads = try makeFakeIslandApp(root + "/Downloads/Agent Island Old.app", helper: "#!/bin/sh\n# old\n")
    try fm.removeItem(atPath: probe.link.path)
    let oldDownloadsTarget = (Registry.canonicalPath(oldDownloads.path) ?? oldDownloads.path) + Probe.helperSuffix
    try fm.createSymbolicLink(atPath: probe.link.path, withDestinationPath: oldDownloadsTarget)
    let oldDownloadsMessage = (root.hasPrefix("/tmp/") || root.hasPrefix("/private/tmp/")) ? "临时或已失效" : "非稳定位置"
    if case .damaged(let message) = probe.inspect(app: app) {
        precondition(message.contains(oldDownloadsMessage), message)
    } else { fatalError("unstable app link should be reported as damaged") }
    do { try reg.attach(.codex, appURL: app); fatalError("unstable app link overwritten") } catch {}
    check(try fm.destinationOfSymbolicLink(atPath: probe.link.path), oldDownloadsTarget)
    precondition(!fm.fileExists(atPath: reg.config(.codex).path))

    let legacy = try makeFakeIslandApp(root + "/Applications/Agent Island Legacy.app", helper: "#!/bin/sh\n# legacy\n")
    try fm.removeItem(atPath: probe.link.path)
    let legacyTarget = (Registry.canonicalPath(legacy.path) ?? legacy.path) + Probe.helperSuffix
    try fm.createSymbolicLink(atPath: probe.link.path, withDestinationPath: legacyTarget)
    check(probe.inspect(app: app), .ready)
    check(probe.removeIfOwned(app: app), false)
    check(try fm.destinationOfSymbolicLink(atPath: probe.link.path), legacyTarget)

    // Failed config write rolls back a newly created probe and leaves invalid config untouched.
    try fm.removeItem(atPath: probe.link.path)
    try fm.createDirectory(atPath: root + "/.codex", withIntermediateDirectories: true)
    let bad = Data("broken".utf8)
    let codex = reg.config(.codex)
    try bad.write(to: codex)
    do { try reg.attach(.codex, appURL: app); fatalError("invalid config accepted") } catch {}
    check(try Data(contentsOf: codex), bad)
    precondition(!fm.fileExists(atPath: probe.link.path))

    let linkedRoot = home + "/probe-linked-root"
    try fm.createDirectory(atPath: linkedRoot, withIntermediateDirectories: true)
    let linkedApp = try makeFakeIslandApp(linkedRoot + "/Applications/Agent Island.app", helper: "#!/bin/sh\n")
    let external = home + "/probe-external"
    try fm.createDirectory(atPath: external, withIntermediateDirectories: true)
    try fm.createSymbolicLink(atPath: linkedRoot + "/.notch-island", withDestinationPath: external)
    let linkedProbe = Probe(root: linkedRoot)
    if case .conflict = linkedProbe.inspect(app: linkedApp) {} else { fatalError("symlinked state dir accepted") }
    do { try linkedProbe.ensure(app: linkedApp); fatalError("symlinked state dir written") } catch {}
    precondition(!fm.fileExists(atPath: external + "/bin/notch-island-hook"))
    try fm.createDirectory(atPath: external + "/bin", withIntermediateDirectories: true)
    let backupHook = external + "/bin/notch-island-hook"
    let linkedHelper = (Registry.canonicalPath(linkedApp.path) ?? linkedApp.path) + Probe.helperSuffix
    try fm.createSymbolicLink(atPath: backupHook, withDestinationPath: linkedHelper)
    precondition(!linkedProbe.removeIfOwned(app: linkedApp))
    check(try fm.destinationOfSymbolicLink(atPath: backupHook), linkedHelper)
    precondition(fm.fileExists(atPath: external + "/bin"))

    let linkedBinRoot = home + "/probe-linked-bin-root"
    try fm.createDirectory(atPath: linkedBinRoot + "/.notch-island", withIntermediateDirectories: true)
    let binBackup = home + "/probe-bin-backup"
    try fm.createDirectory(atPath: binBackup, withIntermediateDirectories: true)
    let linkedApp2 = try makeFakeIslandApp(linkedBinRoot + "/Applications/Agent Island.app", helper: "#!/bin/sh\n")
    let binHook = binBackup + "/notch-island-hook"
    let linkedHelper2 = (Registry.canonicalPath(linkedApp2.path) ?? linkedApp2.path) + Probe.helperSuffix
    try fm.createSymbolicLink(atPath: binHook, withDestinationPath: linkedHelper2)
    try fm.createSymbolicLink(atPath: linkedBinRoot + "/.notch-island/bin", withDestinationPath: binBackup)
    let binLinkedProbe = Probe(root: linkedBinRoot)
    if case .conflict = binLinkedProbe.inspect(app: linkedApp2) {} else { fatalError("symlinked bin dir accepted") }
    precondition(!binLinkedProbe.removeIfOwned(app: linkedApp2))
    check(try fm.destinationOfSymbolicLink(atPath: binHook), linkedHelper2)
    precondition(fm.fileExists(atPath: binBackup))
}

func testSetup() throws {
    requireTempHome()
    let reg = Registry(root: home, resources: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
    let fm = FileManager.default
    for agent in Agent.allCases where !agent.isExternalPlugin {
        let file = reg.config(agent)
        check(reg.connected(agent), false)
        precondition(!fm.fileExists(atPath: file.path))
        let original = Data("{\"other\":1,\"hooks\":{\"Stop\":[{\"command\":\"keep\"}]}}\n".utf8)
        let verbatim = agent == .opencode || agent == .pi
        if !verbatim { try writeFile(file, original) }
        try reg.change(agent, remove: false)
        let first = try Data(contentsOf: file)
        try reg.change(agent, remove: false)
        check(try Data(contentsOf: file), first)
        precondition(reg.connected(agent), agent.rawValue)
        if agent == .codex {
            let obj = try JSONSerialization.jsonObject(with: first) as! Registry.JSON
            let hooks = obj["hooks"] as! [String: [Registry.JSON]]
            check(hooks["Interrupt"]?.count, 1)
            precondition((hooks["Interrupt"]?.first?["hooks"] as? [Registry.JSON])?.first?["command"] as? String != nil)
        }
        if agent == .copilot {
            let obj = try JSONSerialization.jsonObject(with: first) as! Registry.JSON
            let hooks = obj["hooks"] as! [String: [Registry.JSON]]
            check(hooks["Notification"]?.count, nil)
            check(hooks["permissionRequest"]?.count, 1)
            check(hooks["errorOccurred"]?.count, 1)
            check(hooks["userPromptSubmitted"]?.count, 1)
            precondition((hooks["notification"]?.first?["bash"] as? String)?.contains("--event notification ") == true)
        }
        if !verbatim {
            check(try Data(contentsOf: URL(fileURLWithPath: file.path + ".bak-agent-island")), original)
            precondition(String(decoding: first, as: UTF8.self).contains("keep"))
        }
        if agent == .claude {
            var obj = try JSONSerialization.jsonObject(with: first) as! Registry.JSON
            var hooks = obj["hooks"] as! [String: [Registry.JSON]]
            check(hooks["PostToolUseFailure"]?.count, 1)
            var group = hooks["SessionStart"]![0]
            var items = group["hooks"] as! [Registry.JSON]
            items[0]["timeout"] = 7
            items.append(["command":"keep-this-too"])
            group["hooks"] = items; hooks["SessionStart"] = [group]; obj["hooks"] = hooks
            try JSONSerialization.data(withJSONObject: obj).write(to: file)
        }
        if agent == .antigravity {
            var obj = try JSONSerialization.jsonObject(with: first) as! Registry.JSON
            let group = obj["agent-island"] as! Registry.JSON
            check(group.count, 6)
            obj["later"] = true
            try JSONSerialization.data(withJSONObject: obj).write(to: file)
        }
        try reg.change(agent, remove: true)
        check(reg.connected(agent), false)
        if verbatim { precondition(!fm.fileExists(atPath: file.path)) }
        else if agent == .claude {
            let json = String(decoding: try Data(contentsOf: file), as: UTF8.self)
            precondition(json.contains("keep-this-too") && !json.contains("notch-island-hook"))
        } else if agent == .antigravity {
            let result = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! Registry.JSON
            check(result["later"] as? Bool, true); precondition(result["agent-island"] == nil)
        } else { check(try Data(contentsOf: file), original) }
    }
    let bad = Data("broken".utf8)
    try writeFile(reg.config(.codex), bad)
    do { try reg.change(.codex, remove: false); fatalError("invalid JSON accepted") } catch {}
    check(try Data(contentsOf: reg.config(.codex)), bad)
    try fm.removeItem(at: reg.config(.codex))
    let cursorFile = reg.config(.cursor)
    let cursorBackup = URL(fileURLWithPath: cursorFile.path + ".bak-agent-island")
    let sentinel = Data("user-backup-sentinel\n".utf8)
    try sentinel.write(to: cursorBackup)
    try reg.change(.cursor, remove: false)
    check(try Data(contentsOf: cursorBackup), sentinel)
    try reg.change(.cursor, remove: true)
    check(try Data(contentsOf: cursorBackup), sentinel)

    let piFile = reg.config(.pi), piReceipt = reg.receipt(.pi)
    let oldPi = Data("// old agent-island extension notch-island-hook\n".utf8)
    try writeFile(piFile, oldPi)
    do { try reg.change(.pi, remove: false); fatalError("legacy Pi extension overwritten") } catch {
        let message = error.localizedDescription
        precondition(message.contains("备份") && message.contains("手动移走") && message.contains("connect pi"))
        precondition(!message.contains("disconnect pi"))
    }
    check(try Data(contentsOf: piFile), oldPi)
    let legacyBackup = URL(fileURLWithPath: piFile.path + ".user-bak")
    try fm.copyItem(atPath: piFile.path, toPath: legacyBackup.path)
    try fm.removeItem(atPath: piFile.path)
    try reg.change(.pi, remove: false)
    check(reg.connected(.pi), true)
    check(try Data(contentsOf: legacyBackup), oldPi)
    try reg.change(.pi, remove: true)
    check(try Data(contentsOf: legacyBackup), oldPi)

    try writeFile(piFile, oldPi)
    let oldHash = Data(SHA256.hash(data: oldPi)).base64EncodedString()
    try writeFile(piReceipt, Data("{\"installed\":\"\(oldHash)\"}\n".utf8))
    do { try reg.change(.pi, remove: false); fatalError("stale managed Pi overwritten") } catch {
        precondition(error.localizedDescription.contains("disconnect pi") && error.localizedDescription.contains("connect pi"))
    }
    check(try Data(contentsOf: piFile), oldPi)
    check(reg.piUpgradePending(), true)
    try reg.change(.pi, remove: true)
    precondition(!fm.fileExists(atPath: piFile.path))
    try reg.change(.pi, remove: false)
    check(reg.connected(.pi), true)
    check(reg.piUpgradePending(), false)

    let manualPi = Data("// user edit agent-island notch-island-hook\n".utf8)
    try writeFile(piFile, manualPi)
    do { try reg.change(.pi, remove: false); fatalError("manual Pi overwritten") } catch {
        let message = error.localizedDescription
        precondition(message.contains("手动修改") && message.contains("备份") && message.contains("手动移走"))
        precondition(message.contains("disconnect pi") && message.contains("connect pi"))
        precondition(!message.contains("先断开再重新接入"))
    }
    check(try Data(contentsOf: piFile), manualPi)
    do { try reg.change(.pi, remove: true); fatalError("manual Pi removed") } catch {
        let message = error.localizedDescription
        precondition(message.contains("手动修改") && message.contains("备份") && message.contains("手动移走"))
    }
    check(try Data(contentsOf: piFile), manualPi)
    let manualBackup = URL(fileURLWithPath: piFile.path + ".manual-bak")
    try fm.copyItem(atPath: piFile.path, toPath: manualBackup.path)
    try fm.removeItem(atPath: piFile.path)
    try reg.change(.pi, remove: true)
    precondition(!fm.fileExists(atPath: piReceipt.path))
    try reg.change(.pi, remove: false)
    check(reg.connected(.pi), true)
    check(try Data(contentsOf: manualBackup), manualPi)
    try reg.change(.pi, remove: true)
    check(try Data(contentsOf: manualBackup), manualPi)
}

func testExternalAgentsDoNotTouchExports() throws {
    requireTempHome()
    let fm = FileManager.default
    let resources = URL(fileURLWithPath: fm.currentDirectoryPath)
    let reg = Registry(root: home, resources: resources)
    let app = try makeFakeIslandApp(home + "/Applications/Agent Island.app")
    for name in ["DoubaoWork", "WorkBuddy"] {
        try writeFile(URL(fileURLWithPath: home + "/Applications/" + name + ".app/Contents/Info.plist"), Data("<plist><dict/></plist>\n".utf8))
    }
    let sentinelDir = home + "/.notch-island/export/doubao/doubao-agent-island"
    let sentinelFile = sentinelDir + "/README.md"
    let backupFile = sentinelDir + ".bak-agent-island/README.md"
    try writeFile(URL(fileURLWithPath: sentinelFile), Data("old-export-sentinel".utf8))
    try writeFile(URL(fileURLWithPath: backupFile), Data("old-backup-sentinel".utf8))
    let dshConfig = home + "/.dsh/profiles/desktop/package.json"
    let dshOriginal = Data("{\"dependencies\":{\"dsh-agent-island\":\"0.9.0\"},\"keep\":true}\n".utf8)
    try writeFile(URL(fileURLWithPath: dshConfig), dshOriginal)
    for agent in [Agent.dsh, .doubao, .workbuddy] {
        check(reg.installed(agent), false)
        check(reg.connected(agent), false)
        do { try reg.change(agent, remove: false); fatalError("\(agent) direct config accepted") } catch {
            precondition(error.localizedDescription.contains("独立外置插件包"))
        }
        do { try reg.attach(agent, appURL: app); fatalError("\(agent) attach accepted") } catch {
            precondition(error.localizedDescription.contains("独立外置插件包"))
        }
        do { try reg.detach(agent); fatalError("\(agent) detach accepted") } catch {
            precondition(error.localizedDescription.contains("独立外置插件包"))
        }
    }
    check(try Data(contentsOf: URL(fileURLWithPath: sentinelFile)), Data("old-export-sentinel".utf8))
    check(try Data(contentsOf: URL(fileURLWithPath: backupFile)), Data("old-backup-sentinel".utf8))
    check(try Data(contentsOf: URL(fileURLWithPath: dshConfig)), dshOriginal)
    precondition(!fm.fileExists(atPath: dshConfig + ".bak-agent-island"))
    precondition(!fm.fileExists(atPath: home + "/.notch-island/export/workbuddy"))
    // Export directories never imply a live connection, receipt or probe requirement.
    for agent in [Agent.dsh, .doubao, .workbuddy] {
        precondition(!fm.fileExists(atPath: reg.receipt(agent).path))
    }
}
