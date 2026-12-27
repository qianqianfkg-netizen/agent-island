import Foundation
import CryptoKit
import Shared

extension Agent {
    var bundleIDs: [String] {
        switch self {
        case .antigravity: ["com.google.antigravity", "com.google.antigravity-ide"]
        case .dsh: ["com.deepseek.dsh"]
        // Community-observed macOS bundle IDs (not verified against a locally installed app).
        case .doubao: ["com.work.pc.doubao"]
        case .workbuddy: ["com.tencent.workbuddy.mac", "com.workbuddy.workbuddy"]
        case .cursor: ["com.todesktop.230313mzl4w4u92"]
        case .codex: ["com.openai.codex"]
        case .claude: ["com.anthropic.claudefordesktop"]
        case .opencode: ["ai.opencode.desktop"]
        default: []
        }
    }
    var cli: String {
        switch self { case .antigravity: "agy"; case .cursor: "cursor-agent"; default: rawValue }
    }
    var events: [String] {
        switch self {
        case .antigravity: ["SessionStart", "PreInvocation", "PostInvocation", "PreToolUse", "PostToolUse", "Stop"]
        case .cursor: ["sessionStart", "sessionEnd", "beforeSubmitPrompt", "preToolUse", "postToolUse", "stop"]
        case .gemini: ["SessionStart", "SessionEnd", "BeforeAgent", "AfterAgent", "BeforeTool", "AfterTool", "Notification"]
        case .claude: ["SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure", "PermissionRequest", "Notification", "Stop", "StopFailure"]
        case .codex: ["SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest", "Stop", "Interrupt"]
        // Copilot accepts PascalCase aliases, but camelCase is its native key set; include the
        // permission/error events so pending and failure states reach the island.
        case .copilot: ["sessionStart", "sessionEnd", "userPromptSubmitted", "preToolUse", "postToolUse", "postToolUseFailure", "agentStop", "permissionRequest", "errorOccurred", "notification"]
        default: []
        }
    }
}

struct SetupError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Registry {
    typealias JSON = [String: Any]
    let root: String
    let resources: URL
    private let fm = FileManager.default
    private let suffix = ".bak-agent-island"
    private let key = "agent-island"
    private let plugin = "dsh-agent-island"
    var profile: URL { URL(fileURLWithPath: root + "/.dsh/profiles/desktop") }
    var extensions: URL { resources.appendingPathComponent("integrations") }
    func config(_ a: Agent) -> URL {
        let path: String
        switch a {
        case .dsh: return profile.appendingPathComponent("package.json")
        case .antigravity: path = ".gemini/config/hooks.json"
        case .claude: path = ".claude/settings.json"
        case .codex: path = ".codex/hooks.json"
        case .cursor: path = ".cursor/hooks.json"
        case .gemini: path = ".gemini/settings.json"
        case .copilot: path = ".copilot/hooks/agent-island.json"
        case .opencode: path = ".config/opencode/plugins/agent-island.js"
        case .pi: path = ".pi/agent/extensions/agent-island.js"
        case .doubao, .workbuddy: path = ".notch-island/export/" + a.rawValue
        }
        return URL(fileURLWithPath: root + "/" + path)
    }
    func installed(_ a: Agent) -> Bool {
        if let host = PluginHost(agent: a) { return PluginIntegration.hostInstalled(root: root, host: host) }
        let bins = ["/opt/homebrew/bin", "/usr/local/bin", root + "/.local/bin", root + "/.bun/bin", root + "/.opencode/bin", root + "/.pi/agent/bin"]
        if bins.contains(where: { fm.isExecutableFile(atPath: $0 + "/" + a.cli) }) { return true }
        let dir = config(a).deletingLastPathComponent()
        if a == .gemini { return fm.fileExists(atPath: config(a).path) }
        if a == .antigravity { return fm.fileExists(atPath: root + "/.gemini/antigravity") }
        return fm.fileExists(atPath: (a == .copilot || a == .opencode || a == .pi ? dir.deletingLastPathComponent() : dir).path)
    }
    func connected(_ a: Agent) -> Bool {
        // Plugin-based hosts are installed and enabled inside the host; the app only
        // prepares an export and never claims the host accepted it.
        if PluginHost(agent: a) != nil { return false }
        guard let bytes = try? read(config(a)) else { return false }
        if a == .opencode || a == .pi { return bytes == (try? pluginBytes(a)) }
        guard let json = try? JSONSerialization.jsonObject(with: bytes) as? JSON else { return false }
        if a == .dsh { return (json["dependencies"] as? JSON)?[plugin] != nil }
        if a == .antigravity { return (json[key] as? NSDictionary)?.isEqual(to: definition()) == true }
        guard let hooks = json["hooks"] as? JSON else { return false }
        return a.events.allSatisfy { name in
            (hooks[name] as? [NSDictionary])?.contains { $0.isEqual(to: handler(a, name)) } == true
        }
    }
    private func pluginBytes(_ a: Agent = .opencode) throws -> Data { try Data(contentsOf: extensions.appendingPathComponent(a == .pi ? "pi/agent-island.js" : "opencode/notch-island.js")) }
    // An existing Pi extension that differs from the bundled one is left untouched.
    // Callers must show an explicit upgrade path instead of silently overwriting it.
    func piUpgradePending() -> Bool {
        guard let existing = try? read(config(.pi)), let current = try? pluginBytes(.pi) else { return false }
        return existing != current
    }
    private func piUpgradeError() -> SetupError {
        SetupError("检测到旧版 Pi 扩展（已由 Agent Island 安装），未自动覆盖。升级方法：在菜单中先点“移除旧版扩展…”，再点“一键接入…”；或执行 ./install.sh disconnect pi 移除旧版，再执行 ./install.sh connect pi 安装新版。原配置与备份保留。")
    }
    private func piManualError() -> SetupError {
        let path = config(.pi).path
        return SetupError("检测到 Pi 扩展已被手动修改，未自动覆盖或删除。恢复方法：先自行备份当前文件到新的备份路径（不要覆盖已有备份），再手动移走或删除 \(path)；如存在旧安装收据，先执行 ./install.sh disconnect pi 清理，再执行 ./install.sh connect pi 安装新版（菜单中也可先“移除旧版扩展…”再“一键接入…”）；不会改写或删除手改内容，也不会覆盖已有备份。")
    }
    private func piLegacyError() -> SetupError {
        let path = config(.pi).path
        return SetupError("检测到已有 Pi 扩展文件（无安装收据或非本次安装），未自动覆盖。恢复方法：先自行备份当前文件到新的备份路径（不要覆盖已有备份），再手动移走或删除 \(path)，然后执行 ./install.sh connect pi（或在菜单中点“一键接入…”）安装新版；不会自动改写或覆盖备份。")
    }
    private func handler(_ a: Agent, _ event: String) -> JSON {
        let bin = "\"$HOME/.notch-island/bin/notch-island-hook\""
        // A shell builtin skips even dyld startup on a cleanly stopped island.
        // Preserve the payload before the shell redirects asynchronous commands' stdin.
        // Do not retain the host's stdout/stderr pipes while the helper reads it.
        let cmd = "if [ -S \"$HOME/.notch-island/run/island.sock\" ] && [ -x \(bin) ]; then " +
            "{ \(bin) --agent \(a.rawValue) --event \(event) --parent \"$PPID\" <&3 3<&- >/dev/null 2>&1 & } 3<&0; fi; exit 0"
        if a == .cursor { return ["command": cmd] }
        if a == .copilot { return ["type":"command", "bash":cmd, "timeoutSec":1] }
        var h: JSON = ["type":"command", "command":cmd]
        if a == .antigravity {
            h["timeout"] = 1
            return event.hasSuffix("ToolUse") ? ["matcher":"*", "hooks":[h]] : h
        }
        if a == .claude { h["async"] = true }
        if a == .gemini { h["timeout"] = 1000; h["name"] = key }
        var group: JSON = ["hooks":[h]]
        if a == .gemini && event.hasSuffix("Tool") { group["matcher"] = ".*" }
        return group
    }
    private func definition() -> JSON {
        Dictionary(uniqueKeysWithValues: Agent.antigravity.events.map { ($0, [handler(.antigravity, $0)]) })
    }
    private func merge(_ data: Data?, agent a: Agent, remove: Bool) throws -> Data {
        guard var json = try JSONSerialization.jsonObject(with: data ?? Data("{}".utf8)) as? JSON else { throw SetupError("配置不是 JSON 对象") }
        if a == .antigravity {
            if json[key] != nil && (json[key] as? NSDictionary)?.isEqual(to: definition()) != true { throw SetupError("同名 Hook 已存在或被修改，未覆盖") }
            json[key] = remove ? nil : definition()
        } else {
            guard var hooks = (json["hooks"] ?? JSON()) as? JSON else { throw SetupError("hooks 格式不兼容") }
            if !remove && (a == .cursor || a == .copilot) && json["version"] == nil { json["version"] = 1 }
            for event in a.events {
                guard var groups = (hooks[event] ?? [JSON]()) as? [JSON] else { throw SetupError("事件格式不兼容：" + event) }
                let ours = handler(a, event)
                if remove {
                    let nested = (ours["hooks"] as? [JSON])?.first ?? ours
                    let field = a == .copilot ? "bash" : "command"
                    guard let command = nested[field] as? String else { throw SetupError("找不到已登记的命令") }
                    groups = groups.compactMap { group in
                        if group[field] as? String == command { return nil }
                        guard var children = group["hooks"] as? [JSON] else { return group }
                        let original = children.count
                        children.removeAll { $0[field] as? String == command }
                        guard children.count != original else { return group }
                        if children.isEmpty { return nil }
                        var kept = group
                        kept["hooks"] = children
                        return kept
                    }
                } else { groups.removeAll { NSDictionary(dictionary: $0).isEqual(to: ours) } }
                if !remove { groups.append(ours) }
                hooks[event] = groups.isEmpty ? nil : groups
            }
            json["hooks"] = hooks
        }
        let encoded = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) + Data([10])
        let text = String(decoding: encoded, as: UTF8.self)
        if remove && text.contains("notch-island-hook") && text.contains("--agent " + a.rawValue) {
            throw SetupError("仍有手动改动的探针，请核对配置后重试")
        }
        return encoded
    }

    // Resolve symlinks only on the longest existing prefix, then append missing
    // components. Foundation's URL resolution is inconsistent for missing paths under
    // /private/var (and /private/tmp), which would make a valid temporary HOME fail.
    static func canonicalPath(_ path: String) -> String? {
        var current = URL(fileURLWithPath: path).standardizedFileURL.path
        var missing: [String] = []
        while true {
            var info = stat()
            if lstat(current, &info) == 0 {
                guard let resolved = realpath(current, nil) else { return nil }
                defer { free(resolved) }
                var base = String(cString: resolved)
                for part in missing {
                    base = base == "/" ? "/" + part : base + "/" + part
                }
                return base
            }
            guard errno == ENOENT else { return nil }
            let parent = (current as NSString).deletingLastPathComponent
            guard !parent.isEmpty, parent != current else { return nil }
            missing.insert((current as NSString).lastPathComponent, at: 0)
            current = parent
        }
    }
    private func read(_ file: URL) throws -> Data? {
        let parent = file.deletingLastPathComponent()
        guard let base = Registry.canonicalPath(root),
              let resolved = Registry.canonicalPath(parent.path),
              resolved.hasPrefix(base == "/" ? "/" : base + "/") else {
            throw SetupError("配置目录不在用户目录中：" + file.path)
        }
        var info = stat()
        if lstat(file.path, &info) != 0 {
            if errno == ENOENT { return nil }
            throw SetupError("无法检查 " + file.path)
        }
        guard info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(), info.st_size < 16_777_216 else { throw SetupError("拒绝覆盖链接、非本人文件或超大配置：" + file.path) }
        return try Data(contentsOf: file)
    }
    private func backupDetailed(_ file: URL, _ bytes: Data) throws -> (url: URL, created: Bool) {
        var dest = URL(fileURLWithPath: file.path + suffix)
        if let old = try read(dest) {
            if old == bytes { return (dest, false) }
            dest = URL(fileURLWithPath: file.path + "." + UUID().uuidString + suffix)
        }
        try bytes.write(to: dest, options: .withoutOverwriting)
        guard chmod(dest.path, 0o600) == 0, try read(dest) == bytes else { throw SetupError("备份校验失败") }
        return (dest, true)
    }
    private func backup(_ file: URL, _ bytes: Data) throws -> URL { try backupDetailed(file, bytes).url }
    func dshDependency() throws -> String? {
        guard let bytes = try read(config(.dsh)) else { return nil }
        let object: Any
        do { object = try JSONSerialization.jsonObject(with: bytes) }
        catch { throw SetupError("DSH 配置不是 JSON 对象：\(config(.dsh).path)") }
        guard let json = object as? JSON else {
            throw SetupError("DSH 配置不是 JSON 对象：\(config(.dsh).path)")
        }
        guard let deps = json["dependencies"] as? JSON, let value = deps[plugin] else { return nil }
        if let text = value as? String { return text }
        return String(describing: value)
    }
    // Backup existing DSH profile files only; never create DSH config and never overwrite a
    // differing backup. Validate the bundled plugin first so a damaged package fails cleanly.
    func backupDSH() throws -> DSHBackup {
        _ = try DSHPlugin.validateBundled(resources: resources)
        let pluginDir = extensions.appendingPathComponent(plugin)
        var backupPaths: [String] = []
        var created: [String] = []
        var reused: [String] = []
        var skipped: [String] = []
        for file in ["package.json", "cordis.patch.yml", "pnpm-lock.yaml"] {
            let url = profile.appendingPathComponent(file)
            if let data = try read(url) {
                let result = try backupDetailed(url, data)
                backupPaths.append(result.url.path)
                if result.created { created.append(result.url.path) } else { reused.append(result.url.path) }
            } else {
                skipped.append(url.path)
            }
        }
        return DSHBackup(pluginDirectory: pluginDir, backupPaths: backupPaths,
                         createdPaths: created, reusedPaths: reused, skippedFiles: skipped)
    }
    func prepareDSH() throws -> URL {
        try backupDSH().pluginDirectory
    }
    private func hash(_ bytes: Data) -> String { Data(SHA256.hash(data: bytes)).base64EncodedString() }
    private func atomicWrite(_ data: Data, to file: URL) throws {
        let temp = file.path + ".tmp-" + UUID().uuidString
        try data.write(to: URL(fileURLWithPath: temp), options: .withoutOverwriting)
        if rename(temp, file.path) != 0 {
            try? fm.removeItem(atPath: temp)
            throw SetupError("写入配置失败：" + file.path)
        }
    }
    private struct Receipt: Codable { let backup: String?; let original: String?; let installed: String }
    func receipt(_ a: Agent) -> URL { URL(fileURLWithPath: root + "/.notch-island/install/" + a.rawValue + ".json") }

    // Call only after an explicit CLI action or a confirmed menu action. Never restore over later edits.
    func change(_ a: Agent, remove: Bool) throws {
        if let host = PluginHost(agent: a) { throw SetupError("请通过 \(host.displayName) 插件管理器操作") }
        guard a != .dsh else { throw SetupError("请通过 DSH 插件管理器操作") }
        let file = config(a), marker = receipt(a)
        let existing = try read(file)
        let previous = try read(marker).map { try JSONDecoder().decode(Receipt.self, from: $0) }
        if remove {
            guard let previous else { return }
            if let existing {
                let restored: Data?
                if hash(existing) == previous.installed {
                    if let path = previous.backup {
                        guard path.hasPrefix(file.path + "."), path.hasSuffix(suffix), let original = try read(URL(fileURLWithPath: path)), hash(original) == previous.original else { throw SetupError("备份缺失或不一致，保留当前配置") }
                        restored = original
                    } else { restored = nil }
                } else {
                    if a == .pi { throw piManualError() }
                    guard a != .opencode else { throw SetupError("插件已被手动修改，未删除") }
                    restored = try merge(existing, agent: a, remove: true)
                    _ = try backup(file, existing)
                }
                guard try read(file) == existing else { throw SetupError("配置已变化，请重试") }
                if let restored { try atomicWrite(restored, to: file) }
                else { try fm.removeItem(at: file) }
            }
            try fm.removeItem(at: marker)
            return
        }
        if connected(a) { return }
        if let previous {
            if a == .pi, let existing {
                if hash(existing) == previous.installed { throw piUpgradeError() }
                throw piManualError()
            }
            throw SetupError("已接入的配置有改动，请先断开再重新接入")
        }
        if let existing, String(decoding: existing, as: UTF8.self).contains("notch-island-hook") {
            if a == .pi { throw piLegacyError() }
            throw SetupError("检测到已有 Notch Island 探针，请先使用原安装工具断开，避免重复上报")
        }
        let verbatim = a == .opencode || a == .pi
        if verbatim && existing != nil {
            if a == .pi { throw piLegacyError() }
            throw SetupError("同名插件已存在，未覆盖")
        }
        let output = try verbatim ? pluginBytes(a) : merge(existing, agent: a, remove: false)
        for dir in [file, marker] { try fm.createDirectory(at: dir.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
        let copy = try existing.map { try backup(file, $0) }
        let record = Receipt(backup: copy?.path, original: existing.map(hash), installed: hash(output))
        try JSONEncoder().encode(record).write(to: marker, options: .withoutOverwriting)
        do {
            guard try read(file) == existing else { throw SetupError("配置已变化，请重试") }
            try atomicWrite(output, to: file)
            chmod(file.path, 0o600)
        } catch { try? fm.removeItem(at: marker); throw error }
    }

    // Menu-confirmed connect/disconnect path. Probe installation happens only after the
    // user confirms; a failed config write rolls back a newly created probe link.
    func attach(_ a: Agent, appURL: URL) throws {
        if let host = PluginHost(agent: a) { throw SetupError("请通过 \(host.displayName) 插件管理器操作") }
        guard a != .dsh else { throw SetupError("请通过 DSH 插件管理器操作") }
        let probe = Probe(root: root)
        let created = try probe.ensure(app: appURL)
        do { try change(a, remove: false) }
        catch {
            if created { _ = probe.removeIfOwned(app: appURL) }
            throw error
        }
    }

    @discardableResult
    func detach(_ a: Agent, appURL: URL) throws -> Bool {
        if let host = PluginHost(agent: a) { throw SetupError("请通过 \(host.displayName) 插件管理器操作") }
        guard a != .dsh else { throw SetupError("请通过 DSH 插件管理器操作") }
        try change(a, remove: true)
        if !hasAnyConnection() { return Probe(root: root).removeIfOwned(app: appURL) }
        return false
    }

    func hasAnyConnection() -> Bool {
        if Agent.allCases.contains(where: { a in
            fm.fileExists(atPath: receipt(a).path) || connected(a)
        }) { return true }
        return PluginHost.allCases.contains { PluginIntegration.hasExport(root: root, host: $0) }
    }
}
