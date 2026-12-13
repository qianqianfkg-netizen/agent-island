import Foundation
import CryptoKit
import Shared

extension Agent {
    var bundleIDs: [String] {
        switch self {
        case .antigravity: ["com.google.antigravity", "com.google.antigravity-ide"]
        case .dsh: ["com.deepseek.dsh"]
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
        case .claude: ["SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest", "Notification", "Stop", "StopFailure"]
        case .codex: ["SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest", "Stop"]
        case .copilot: ["SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Stop", "notification"]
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
        }
        return URL(fileURLWithPath: root + "/" + path)
    }
    func installed(_ a: Agent) -> Bool {
        let bins = ["/opt/homebrew/bin", "/usr/local/bin", root + "/.local/bin", root + "/.bun/bin", root + "/.opencode/bin"]
        if bins.contains(where: { fm.isExecutableFile(atPath: $0 + "/" + a.cli) }) { return true }
        let dir = config(a).deletingLastPathComponent()
        if a == .gemini { return fm.fileExists(atPath: config(a).path) }
        if a == .antigravity { return fm.fileExists(atPath: root + "/.gemini/antigravity") }
        return fm.fileExists(atPath: (a == .copilot || a == .opencode ? dir.deletingLastPathComponent() : dir).path)
    }
    func connected(_ a: Agent) -> Bool {
        guard let bytes = try? read(config(a)) else { return false }
        if a == .opencode { return bytes == (try? pluginBytes()) }
        guard let json = try? JSONSerialization.jsonObject(with: bytes) as? JSON else { return false }
        if a == .dsh { return (json["dependencies"] as? JSON)?[plugin] != nil }
        if a == .antigravity { return (json[key] as? NSDictionary)?.isEqual(to: definition()) == true }
        guard let hooks = json["hooks"] as? JSON else { return false }
        return a.events.allSatisfy { name in
            (hooks[name] as? [NSDictionary])?.contains { $0.isEqual(to: handler(a, name)) } == true
        }
    }
    private func pluginBytes() throws -> Data { try Data(contentsOf: extensions.appendingPathComponent("opencode/notch-island.js")) }
    private func handler(_ a: Agent, _ event: String) -> JSON {
        let bin = "\"$HOME/.notch-island/bin/notch-island-hook\""
        let cmd = "[ -x \(bin) ] && exec \(bin) --agent \(a.rawValue) --event \(event) || exit 0"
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
                groups.removeAll { NSDictionary(dictionary: $0).isEqual(to: ours) }
                if !remove { groups.append(ours) }
                hooks[event] = groups.isEmpty ? nil : groups
            }
            json["hooks"] = hooks
        }
        return try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) + Data([10])
    }

    private func read(_ file: URL) throws -> Data? {
        var info = stat()
        if lstat(file.path, &info) != 0 {
            if errno == ENOENT { return nil }
            throw SetupError("无法检查 " + file.path)
        }
        guard info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(), info.st_size < 16_777_216 else { throw SetupError("拒绝覆盖链接、非本人文件或超大配置：" + file.path) }
        return try Data(contentsOf: file)
    }
    private func backup(_ file: URL, _ bytes: Data) throws -> URL {
        var dest = URL(fileURLWithPath: file.path + suffix)
        if let old = try read(dest) {
            if old == bytes { return dest }
            dest = URL(fileURLWithPath: file.path + "." + UUID().uuidString + suffix)
        }
        try bytes.write(to: dest, options: .withoutOverwriting)
        guard chmod(dest.path, 0o600) == 0, try read(dest) == bytes else { throw SetupError("备份校验失败") }
        return dest
    }
    func prepareDSH() throws -> URL {
        for file in ["package.json", "cordis.patch.yml", "pnpm-lock.yaml"] {
            let url = profile.appendingPathComponent(file)
            if let data = try read(url) { _ = try backup(url, data) }
        }
        return extensions.appendingPathComponent(plugin)
    }
    private func hash(_ bytes: Data) -> String { Data(SHA256.hash(data: bytes)).base64EncodedString() }
    private struct Receipt: Codable { let backup: String?; let original: String?; let installed: String }
    func receipt(_ a: Agent) -> URL { URL(fileURLWithPath: root + "/.notch-island/install/" + a.rawValue + ".json") }

    // Call only after an explicit CLI action or a confirmed menu action. Never restore over later edits.
    func change(_ a: Agent, remove: Bool) throws {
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
                    guard a != .opencode else { throw SetupError("插件已被手动修改，未删除") }
                    restored = try merge(existing, agent: a, remove: true)
                    _ = try backup(file, existing)
                }
                guard try read(file) == existing else { throw SetupError("配置已变化，请重试") }
                if let restored { try restored.write(to: file, options: .atomic) }
                else { try fm.removeItem(at: file) }
            }
            try fm.removeItem(at: marker)
            return
        }
        if connected(a) { return }
        guard previous == nil else { throw SetupError("已接入的配置有改动，请先断开再重新接入") }
        if a == .opencode && existing != nil { throw SetupError("同名插件已存在，未覆盖") }
        let output = try a == .opencode ? pluginBytes() : merge(existing, agent: a, remove: false)
        for dir in [file, marker] { try fm.createDirectory(at: dir.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
        let copy = try existing.map { try backup(file, $0) }
        let record = Receipt(backup: copy?.path, original: existing.map(hash), installed: hash(output))
        try JSONEncoder().encode(record).write(to: marker, options: .withoutOverwriting)
        do {
            guard try read(file) == existing else { throw SetupError("配置已变化，请重试") }
            try output.write(to: file, options: .atomic)
            chmod(file.path, 0o600)
        } catch { try? fm.removeItem(at: marker); throw error }
    }
}
