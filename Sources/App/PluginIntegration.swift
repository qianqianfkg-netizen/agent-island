import Foundation
import CryptoKit
import Shared

enum PluginHost: String, CaseIterable {
    case doubao, workbuddy

    init?(agent: Agent) {
        switch agent {
        case .doubao: self = .doubao
        case .workbuddy: self = .workbuddy
        default: return nil
        }
    }

    var agent: Agent {
        switch self {
        case .doubao: .doubao
        case .workbuddy: .workbuddy
        }
    }

    var integrationDirectory: String {
        switch self {
        case .doubao: "doubao-agent-island"
        case .workbuddy: "workbuddy-agent-island"
        }
    }

    // Relative to the integration/marketplace root that is exported as a ZIP.
    var pluginSubpath: String {
        switch self {
        case .doubao: ""
        case .workbuddy: "plugins/agent-island"
        }
    }

    var manifestRelativePath: String {
        switch self {
        case .doubao: "plugin.json"
        case .workbuddy: "plugins/agent-island/.codebuddy-plugin/plugin.json"
        }
    }

    var marketplaceRelativePath: String? {
        switch self {
        case .doubao: nil
        case .workbuddy: ".codebuddy-plugin/marketplace.json"
        }
    }

    var hooksRelativePath: String {
        switch self {
        case .doubao: "com.doubao/hooks/hooks.json"
        case .workbuddy: "plugins/agent-island/hooks/hooks.json"
        }
    }

    var scriptRelativePath: String {
        switch self {
        case .doubao: "com.doubao/hooks/agent-island.sh"
        case .workbuddy: "plugins/agent-island/hooks/agent-island.sh"
        }
    }

    // Relative to the plugin root (PLUGIN_ROOT / CODEBUDDY_PLUGIN_ROOT).
    var hookScriptRelativePath: String {
        switch self {
        case .doubao: "com.doubao/hooks/agent-island.sh"
        case .workbuddy: "hooks/agent-island.sh"
        }
    }

    var readmeRelativePath: String {
        switch self {
        case .doubao: "README.md"
        case .workbuddy: "plugins/agent-island/README.md"
        }
    }

    var requiredFiles: [String] {
        switch self {
        case .doubao:
            ["plugin.json", "com.doubao/hooks/hooks.json", "com.doubao/hooks/agent-island.sh", "README.md"]
        case .workbuddy:
            [".codebuddy-plugin/marketplace.json",
             "plugins/agent-island/.codebuddy-plugin/plugin.json",
             "plugins/agent-island/hooks/hooks.json",
             "plugins/agent-island/hooks/agent-island.sh",
             "plugins/agent-island/README.md"]
        }
    }

    var appNames: [String] {
        switch self {
        case .doubao: ["DoubaoWork"]
        case .workbuddy: ["WorkBuddy"]
        }
    }

    var displayName: String { agent.name }

    var events: [String] {
        switch self {
        case .doubao: ["UserPromptSubmit", "PreToolUse", "PostToolUse", "Stop"]
        case .workbuddy:
            ["SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PostToolUse",
             "PostToolUseFailure", "PermissionRequest", "Notification", "Stop", "StopFailure"]
        }
    }

    var pluginRootVariable: String {
        switch self {
        case .doubao: "$PLUGIN_ROOT"
        case .workbuddy: "${CODEBUDDY_PLUGIN_ROOT}"
        }
    }

    var expectedHookCommand: String {
        "sh \"\(pluginRootVariable)/\(hookScriptRelativePath)\""
    }

    var marketplaceName: String? {
        switch self {
        case .doubao: nil
        case .workbuddy: "agent-island-local"
        }
    }
}

struct PluginIntegrity: Equatable {
    let directory: URL
    let pluginDirectory: URL
    let host: PluginHost
    let name: String
    let version: String
    let files: [String]
    let digest: String
    let hookCommand: String
    let events: [String]
}

struct PluginExportResult: Equatable {
    let host: PluginHost
    let version: String
    let digest: String
    let pluginPath: String
    let marketplacePath: String?
    let zipPath: String
    let backupPaths: [String]
    let preview: String
    let steps: String

    var backupSummary: String {
        backupPaths.isEmpty ? "没有旧导出包需要备份（未创建备份文件）" :
            "已备份旧导出包（未覆盖已有备份）：" + backupPaths.joined(separator: "、")
    }
}

struct PluginPlan: Equatable {
    enum State: Equatable {
        case notInstalled
        case fresh(version: String)
        case existing(exportedVersion: String?, matchesBundled: Bool)
    }
    let host: PluginHost
    let integrationPath: String
    let pluginPath: String
    let marketplacePath: String?
    let exportDirectory: String
    let zipPath: String
    let version: String
    let digest: String
    let state: State
    let preview: String

    var stateDescription: String {
        switch state {
        case .notInstalled:
            return "未检测到 \(host.displayName) 桌面应用（\(host.appNames.map { $0 + ".app" }.joined(separator: " / "))）"
        case .fresh(let version):
            return "待导出随包插件 agent-island \(version)（仍需在 \(host.displayName) 插件管理中手动安装并确认）"
        case .existing(let exportedVersion, let matches):
            if matches {
                return "已导出当前版本（\(exportedVersion ?? version)），仍需在 \(host.displayName) 插件管理中确认；不代表已接入"
            }
            return "已有导出包（\(exportedVersion ?? "版本未知")），与随包版本 \(version) 不一致，需要重新导出；不代表已接入"
        }
    }

    var installSteps: String {
        switch host {
        case .doubao:
            return """
            安装步骤（需你本人在豆包工作客户端确认，Agent Island 不登录或上传账号）：
            1. 打开独立的豆包工作桌面客户端（DoubaoWork.app）。
            2. 进入 插件·技能·伙伴 → 插件 → 添加/上传插件（个人 ZIP 导入；Hooks 仅支持个人插件）。
            3. 选择上面的 ZIP（仅自己可见），上传后按界面提示启用 agent-island。
            4. 新建一个工作任务验证状态；卸载时在插件管理中停用/移除 agent-island。
            应用不会直接改写豆包工作配置，也不会操作线上账号；完成客户端内确认前不算接入完成。
            """
        case .workbuddy:
            let market = marketplacePath ?? pluginPath
            return """
            安装步骤（需你本人在 WorkBuddy 中确认，Agent Island 不改写 WorkBuddy 配置）：
            1. 打开 WorkBuddy 桌面端（5.3.5+ 官方更新日志起支持扩展插件 Hook）。
            2. 方式一：插件页面 → + → 添加插件市场，选择上面的本地市场目录：
               \(market)
               然后在插件列表中安装并启用 agent-island。
            3. 方式二（官方本地路径市场，WorkBuddy Code CLI v1.16.0+ / 内置 codebuddy，由你自行执行）：
               /plugin marketplace add "\(market)"
               /plugin install agent-island@agent-island-local
               然后 /reload-plugins 或重启宿主。
            4. 卸载：在 WorkBuddy 插件管理中停用/卸载 agent-island，或执行：
               /plugin uninstall agent-island@agent-island-local
            应用不会直接改写 WorkBuddy 配置；完成宿主内确认前不算接入完成。
            """
        }
    }
}

enum PluginIntegration {
    private static let fm = FileManager.default
    private static let exportRootName = ".notch-island/export"

    private static func validVersion(_ version: String) -> Bool {
        guard !version.isEmpty, version.count <= 64 else { return false }
        let allowed = CharacterSet(charactersIn: "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz.-+")
        guard version.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        return version.unicodeScalars.contains(where: { CharacterSet.decimalDigits.contains($0) })
    }

    private static func readRegular(_ path: String, max: Int = 16_777_216) throws -> Data {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size > 0, info.st_size < max,
              let data = fm.contents(atPath: path) else {
            throw SetupError("随包插件文件缺失、为空或不是普通文件：\(path)。请重新获取完整的 Agent Island.app。")
        }
        return data
    }

    private static func jsonObject(_ data: Data, _ label: String) throws -> [String: Any] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SetupError("随包插件 \(label) 不是 JSON 对象。请重新获取完整的 Agent Island.app。")
        }
        return object
    }

    private static func validateHooks(_ host: PluginHost, data: Data, label: String) throws -> String {
        let root = try jsonObject(data, label)
        guard let hooks = root["hooks"] as? [String: Any] else {
            throw SetupError("随包插件 \(label) 缺少 hooks 对象。请重新获取完整的 Agent Island.app。")
        }
        guard Set(hooks.keys) == Set(host.events) else {
            throw SetupError("随包插件 \(label) 事件集合不符合预期：\(hooks.keys.sorted().joined(separator: "、"))。")
        }
        var command = ""
        for event in host.events {
            guard let groups = hooks[event] as? [[String: Any]], !groups.isEmpty else {
                throw SetupError("随包插件 \(label) 缺少事件配置：\(event)。")
            }
            for group in groups {
                guard let handlers = group["hooks"] as? [[String: Any]], !handlers.isEmpty else {
                    throw SetupError("随包插件 \(label) 的 \(event) 缺少 Handler。")
                }
                for handler in handlers {
                    guard handler["type"] as? String == "command",
                          let value = handler["command"] as? String, value == host.expectedHookCommand else {
                        throw SetupError("随包插件 \(label) 的 \(event) Hook 命令不符合预期。")
                    }
                    if let timeout = handler["timeout"] as? Int, !(1...600).contains(timeout) {
                        throw SetupError("随包插件 \(label) 的 \(event) timeout 超出 1～600 秒。")
                    }
                    if handler["async"] as? Bool == true {
                        throw SetupError("随包插件 \(label) 的 \(event) 不应使用 async Handler。")
                    }
                    command = value
                }
            }
        }
        return command
    }

    private static func validateManifest(_ host: PluginHost, directory: URL) throws -> (name: String, version: String) {
        let manifestPath = directory.appendingPathComponent(host.manifestRelativePath).path
        let manifest = try jsonObject(try readRegular(manifestPath), "plugin.json")
        guard let name = manifest["name"] as? String, name == "agent-island",
              let version = manifest["version"] as? String, validVersion(version),
              let description = manifest["description"] as? String, !description.isEmpty else {
            throw SetupError("随包插件清单无效：\(manifestPath)。请重新获取完整的 Agent Island.app。")
        }
        if let marketplacePath = host.marketplaceRelativePath {
            let marketURL = directory.appendingPathComponent(marketplacePath)
            let market = try jsonObject(try readRegular(marketURL.path), "marketplace.json")
            guard market["name"] as? String == host.marketplaceName,
                  let plugins = market["plugins"] as? [[String: Any]],
                  let entry = plugins.first(where: { $0["name"] as? String == name }),
                  entry["source"] as? String == "./plugins/agent-island",
                  entry["version"] as? String == version else {
                throw SetupError("随包插件市场清单无效：\(marketURL.path)。请重新获取完整的 Agent Island.app。")
            }
        }
        return (name, version)
    }

    static func validateBundled(resources: URL, host: PluginHost) throws -> PluginIntegrity {
        let dir = resources.appendingPathComponent("integrations").appendingPathComponent(host.integrationDirectory)
        let path = dir.path
        var info = stat()
        guard lstat(path, &info) == 0 else {
            throw SetupError("随包 \(host.displayName) 插件目录缺失：\(path)。请重新获取完整的 Agent Island.app。")
        }
        guard info.st_mode & S_IFMT == S_IFDIR else {
            throw SetupError("随包 \(host.displayName) 插件路径不是普通目录：\(path)。请重新获取完整的 Agent Island.app。")
        }
        guard let canonicalDir = Registry.canonicalPath(path),
              let canonicalResources = Registry.canonicalPath(resources.path),
              canonicalDir.hasPrefix(canonicalResources == "/" ? "/" : canonicalResources + "/") else {
            throw SetupError("随包 \(host.displayName) 插件目录越界或无法解析：\(path)。请重新获取完整的 Agent Island.app。")
        }
        var digest = SHA256()
        var files: [String] = []
        for relative in host.requiredFiles {
            let file = dir.appendingPathComponent(relative)
            let data = try readRegular(file.path)
            digest.update(data: Data(relative.utf8))
            digest.update(data: Data([0]))
            digest.update(data: data)
            files.append(relative)
        }
        let manifest = try validateManifest(host, directory: dir)
        let hooksURL = dir.appendingPathComponent(host.hooksRelativePath)
        let command = try validateHooks(host, data: try readRegular(hooksURL.path), label: host.hooksRelativePath)
        let scriptURL = dir.appendingPathComponent(host.scriptRelativePath)
        let script = String(decoding: try readRegular(scriptURL.path), as: UTF8.self)
        guard script.contains("notch-island-hook"), script.contains("--agent \(host.agent.rawValue)"),
              script.contains("exit 0"), !script.contains("echo "), !script.contains("printf ") else {
            throw SetupError("随包 \(host.displayName) Hook 脚本无效：\(scriptURL.path)。请重新获取完整的 Agent Island.app。")
        }
        let digestHex = digest.finalize().map { String(format: "%02x", $0) }.joined()
        let pluginDir = host.pluginSubpath.isEmpty ? dir : dir.appendingPathComponent(host.pluginSubpath)
        return PluginIntegrity(directory: dir, pluginDirectory: pluginDir, host: host,
                               name: manifest.name, version: manifest.version, files: files,
                               digest: digestHex, hookCommand: command, events: host.events)
    }

    static func stableBundled(root: String, resources: URL, appURL: URL, host: PluginHost) throws -> PluginIntegrity {
        let probe = Probe(root: root)
        if let message = probe.locationProblem(appURL) {
            throw SetupError(message + " \(host.displayName) 插件必须位于稳定的应用位置，避免宿主之后找不到本地插件。")
        }
        if let message = probe.bundleProblem(appURL) {
            throw SetupError(message)
        }
        let integrity = try validateBundled(resources: resources, host: host)
        guard let app = Registry.canonicalPath(appURL.path),
              let plugin = Registry.canonicalPath(integrity.directory.path),
              plugin.hasPrefix(app + "/Contents/Resources/") else {
            throw SetupError("随包 \(host.displayName) 插件不在当前应用包内，拒绝使用：\(integrity.directory.path)。请从“应用程序”中的 Agent Island.app 重试。")
        }
        return integrity
    }

    private static func isAppBundle(_ path: String) -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return false }
        var plist = stat()
        return lstat(path + "/Contents/Info.plist", &plist) == 0 && plist.st_mode & S_IFMT == S_IFREG
    }

    static func hostAppURL(root: String, host: PluginHost) -> URL? {
        for base in [root + "/Applications", "/Applications"] {
            for name in host.appNames {
                let path = base + "/" + name + ".app"
                if isAppBundle(path) { return URL(fileURLWithPath: path) }
            }
        }
        return nil
    }

    static func hostInstalled(root: String, host: PluginHost) -> Bool {
        hostAppURL(root: root, host: host) != nil
    }

    static func exportDirectory(root: String, host: PluginHost) -> String {
        root + "/" + exportRootName + "/" + host.agent.rawValue
    }

    private static func targetPaths(root: String, host: PluginHost) -> (exportRoot: String, dir: String, zip: String) {
        let exportRoot = exportDirectory(root: root, host: host)
        let dir = exportRoot + "/" + host.integrationDirectory
        return (exportRoot, dir, dir + ".zip")
    }

    private static func safeDirectoryState(_ path: String) throws -> Bool {
        var info = stat()
        if lstat(path, &info) != 0 {
            if errno == ENOENT { return false }
            throw SetupError("无法检查路径：\(path)")
        }
        guard info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid() else {
            throw SetupError("检测到路径是符号链接或非本人目录，未写入、覆盖或清理：\(path)。请先自行备份并移走该路径后重试。")
        }
        return true
    }

    // Reject a symlinked ~/.notch-island or export ancestor before reading, writing or deleting.
    private static func checkChain(root: String, host: PluginHost) throws -> Bool {
        guard try safeDirectoryState(root + "/.notch-island") else { return false }
        guard try safeDirectoryState(root + "/.notch-island/export") else { return false }
        return try safeDirectoryState(exportDirectory(root: root, host: host))
    }

    static func hasExport(root: String, host: PluginHost) -> Bool {
        guard (try? checkChain(root: root, host: host)) == true else { return false }
        let paths = targetPaths(root: root, host: host)
        var info = stat()
        return lstat(paths.dir, &info) == 0 || lstat(paths.zip, &info) == 0
    }

    private static func preview(for integrity: PluginIntegrity, host: PluginHost) -> String {
        """
        插件：agent-island \(integrity.version)（\(host.displayName)）
        事件：\(host.events.joined(separator: "、"))
        Hook 命令：\(integrity.hookCommand)
        脚本：\(host.hookScriptRelativePath) → ~/.notch-island/bin/notch-island-hook --agent \(host.agent.rawValue)
        原生探针：~/.notch-island/bin/notch-island-hook（确认导出时按需安装；缺失时插件静默不生效）
        隐私：只发送会话 ID、工作区、工具名/调用 ID 与安全摘要；不发送提示词、工具参数/结果、助手回复或转录文件；stdout 为空，不返回审批决策。
        """
    }

    private static func exportedVersion(at directory: String, host: PluginHost) -> String? {
        var info = stat()
        let path = directory + "/" + host.manifestRelativePath
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size > 0, info.st_size < 1_048_576,
              let data = fm.contents(atPath: path),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["name"] as? String == "agent-island",
              let version = object["version"] as? String, validVersion(version) else { return nil }
        return version
    }

    private static func exportedMatches(_ directory: String, host: PluginHost, digest expected: String) -> Bool {
        var digest = SHA256()
        for relative in host.requiredFiles {
            let path = directory + "/" + relative
            var info = stat()
            guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_uid == getuid(), info.st_size > 0, info.st_size < 16_777_216,
                  let data = fm.contents(atPath: path) else { return false }
            digest.update(data: Data(relative.utf8))
            digest.update(data: Data([0]))
            digest.update(data: data)
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined() == expected
    }

    static func plan(root: String, resources: URL, appURL: URL, host: PluginHost) throws -> PluginPlan {
        let integrity = try stableBundled(root: root, resources: resources, appURL: appURL, host: host)
        let paths = targetPaths(root: root, host: host)
        let exportRoot = exportDirectory(root: root, host: host)
        _ = try checkChain(root: root, host: host)
        var dirInfo = stat()
        let dirExists = lstat(paths.dir, &dirInfo) == 0
        if dirExists && (dirInfo.st_mode & S_IFMT == S_IFLNK || dirInfo.st_mode & S_IFMT != S_IFDIR) {
            throw SetupError("检测到导出路径不是普通目录，未覆盖：\(paths.dir)。请先自行备份并移走该路径后重试。")
        }
        var zipInfo = stat()
        let zipExists = lstat(paths.zip, &zipInfo) == 0
        if zipExists && (zipInfo.st_mode & S_IFMT == S_IFLNK || zipInfo.st_mode & S_IFMT != S_IFREG) {
            throw SetupError("检测到导出路径不是普通文件，未覆盖：\(paths.zip)。请先自行备份并移走该路径后重试。")
        }
        let state: PluginPlan.State
        if !hostInstalled(root: root, host: host) {
            state = .notInstalled
        } else if dirExists || zipExists {
            let version = dirExists ? exportedVersion(at: paths.dir, host: host) : nil
            let matches = dirExists && exportedMatches(paths.dir, host: host, digest: integrity.digest)
            state = .existing(exportedVersion: version, matchesBundled: matches)
        } else {
            state = .fresh(version: integrity.version)
        }
        let pluginPath = paths.dir + (host.pluginSubpath.isEmpty ? "" : "/" + host.pluginSubpath)
        return PluginPlan(host: host,
                          integrationPath: integrity.directory.path,
                          pluginPath: pluginPath,
                          marketplacePath: host.marketplaceRelativePath == nil ? nil : paths.dir,
                          exportDirectory: exportRoot,
                          zipPath: paths.zip,
                          version: integrity.version,
                          digest: integrity.digest,
                          state: state,
                          preview: preview(for: integrity, host: host))
    }

    private static func ensureDirectory(_ path: String) throws {
        var info = stat()
        if lstat(path, &info) == 0 {
            guard info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid() else {
                throw SetupError("检测到同名路径不是本人普通目录，未覆盖：\(path)")
            }
            return
        }
        guard errno == ENOENT else { throw SetupError("无法检查路径：\(path)") }
        if mkdir(path, 0o700) != 0 {
            if errno == EEXIST, lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid() { return }
            throw SetupError("无法创建目录：\(path)（\(String(cString: strerror(errno)))）")
        }
    }

    private static func runDitto(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch {
            throw SetupError("无法调用系统 ditto 生成或校验插件 ZIP：\(error.localizedDescription)")
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw SetupError("生成或校验插件 ZIP 失败（ditto 退出码 \(process.terminationStatus)）")
        }
    }

    private static func copyRequiredFiles(from source: URL, to destination: URL, host: PluginHost) throws {
        for relative in host.requiredFiles {
            let src = source.appendingPathComponent(relative)
            let data = try readRegular(src.path)
            let dest = destination.appendingPathComponent(relative)
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            try data.write(to: dest, options: .withoutOverwriting)
            chmod(dest.path, relative.hasSuffix(".sh") ? 0o700 : 0o600)
        }
    }

    private static func verifyZip(_ zip: URL, against source: URL, host: PluginHost, parent: String) throws {
        let verify = parent + "/.verify-" + UUID().uuidString
        defer { try? fm.removeItem(atPath: verify) }
        try runDitto(["-x", "-k", zip.path, verify])
        for relative in host.requiredFiles {
            let expected = try readRegular(source.appendingPathComponent(relative).path)
            let actual = try readRegular(verify + "/" + relative)
            guard actual == expected else {
                throw SetupError("插件 ZIP 校验失败：\(relative) 与源文件不一致。")
            }
        }
    }

    private static func backupTarget(_ path: String) throws -> String? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        guard info.st_mode & S_IFMT != S_IFLNK, info.st_uid == getuid() else {
            throw SetupError("检测到导出路径是符号链接或非本人文件，未覆盖：\(path)")
        }
        var candidate = path + ".bak-agent-island"
        var n = 1
        while lstat(candidate, &info) == 0 {
            candidate = path + "." + String(n) + ".bak-agent-island"
            n += 1
        }
        try fm.moveItem(atPath: path, toPath: candidate)
        return candidate
    }

    static func export(root: String, resources: URL, appURL: URL, host: PluginHost) throws -> PluginExportResult {
        let integrity = try stableBundled(root: root, resources: resources, appURL: appURL, host: host)
        guard hostInstalled(root: root, host: host) else {
            throw SetupError("未检测到 \(host.displayName) 桌面应用，未导出或修改任何配置。请先安装 \(host.appNames.map { $0 + ".app" }.joined(separator: " / ")) 后重试。")
        }
        let paths = targetPaths(root: root, host: host)
        _ = try checkChain(root: root, host: host)
        try ensureDirectory(root + "/.notch-island")
        try ensureDirectory(root + "/.notch-island/export")
        try ensureDirectory(paths.exportRoot)
        guard try checkChain(root: root, host: host) else {
            throw SetupError("无法创建导出目录：\(paths.exportRoot)")
        }
        for path in [paths.dir, paths.zip] {
            var info = stat()
            if lstat(path, &info) == 0 {
                if info.st_mode & S_IFMT == S_IFLNK || info.st_uid != getuid() ||
                    (path == paths.dir ? info.st_mode & S_IFMT != S_IFDIR : info.st_mode & S_IFMT != S_IFREG) {
                    throw SetupError("检测到导出路径不是可覆盖的普通文件/目录，未覆盖：\(path)。请先自行备份并移走该路径后重试。")
                }
            } else if errno != ENOENT {
                throw SetupError("无法检查导出路径：\(path)")
            }
        }
        let token = UUID().uuidString
        let stageDir = paths.exportRoot + "/.stage-" + token
        let stageZip = paths.exportRoot + "/.stage-" + token + ".zip"
        try ensureDirectory(stageDir)
        defer {
            try? fm.removeItem(atPath: stageDir)
            try? fm.removeItem(atPath: stageZip)
        }
        try copyRequiredFiles(from: integrity.directory, to: URL(fileURLWithPath: stageDir), host: host)
        try runDitto(["-c", "-k", "--norsrc", "--noextattr", "--noqtn", stageDir, stageZip])
        guard fm.fileExists(atPath: stageZip) else { throw SetupError("插件 ZIP 未生成：\(stageZip)") }
        try verifyZip(URL(fileURLWithPath: stageZip), against: URL(fileURLWithPath: stageDir), host: host, parent: paths.exportRoot)

        var backups: [(original: String, backup: String)] = []
        var movedDir = false
        var movedZip = false
        do {
            if let backup = try backupTarget(paths.dir) { backups.append((paths.dir, backup)) }
            if let backup = try backupTarget(paths.zip) { backups.append((paths.zip, backup)) }
            try fm.moveItem(atPath: stageDir, toPath: paths.dir)
            movedDir = true
            try fm.moveItem(atPath: stageZip, toPath: paths.zip)
            movedZip = true
            guard exportedMatches(paths.dir, host: host, digest: integrity.digest) else {
                throw SetupError("导出插件校验失败：文件与随包内容不一致。")
            }
        } catch {
            if movedDir { try? fm.removeItem(atPath: paths.dir) }
            if movedZip { try? fm.removeItem(atPath: paths.zip) }
            for item in backups.reversed() where !fm.fileExists(atPath: item.original) {
                try? fm.moveItem(atPath: item.backup, toPath: item.original)
            }
            throw error
        }
        let pluginPath = paths.dir + (host.pluginSubpath.isEmpty ? "" : "/" + host.pluginSubpath)
        return PluginExportResult(host: host,
                                  version: integrity.version,
                                  digest: integrity.digest,
                                  pluginPath: pluginPath,
                                  marketplacePath: host.marketplaceRelativePath == nil ? nil : paths.dir,
                                  zipPath: paths.zip,
                                  backupPaths: backups.map(\.backup),
                                  preview: preview(for: integrity, host: host),
                                  steps: planSteps(host: host, marketplacePath: host.marketplaceRelativePath == nil ? nil : paths.dir, pluginPath: pluginPath))
    }

    private static func planSteps(host: PluginHost, marketplacePath: String?, pluginPath: String) -> String {
        let plan = PluginPlan(host: host, integrationPath: "", pluginPath: pluginPath,
                              marketplacePath: marketplacePath, exportDirectory: "", zipPath: "",
                              version: "", digest: "", state: .fresh(version: ""), preview: "")
        return plan.installSteps
    }

    @discardableResult
    static func removeExport(root: String, host: PluginHost) throws -> [String] {
        let paths = targetPaths(root: root, host: host)
        guard try checkChain(root: root, host: host) else { return [] }
        var removed: [String] = []
        for (path, isDir) in [(paths.dir, true), (paths.zip, false)] {
            var info = stat()
            if lstat(path, &info) != 0 { continue }
            guard info.st_uid == getuid(), info.st_mode & S_IFMT != S_IFLNK,
                  isDir ? info.st_mode & S_IFMT == S_IFDIR : info.st_mode & S_IFMT == S_IFREG else {
                throw SetupError("导出路径不是本人普通文件/目录，未清理：\(path)")
            }
            try fm.removeItem(atPath: path)
            removed.append(path)
        }
        rmdir(paths.exportRoot)
        rmdir(root + "/.notch-island/export")
        return removed
    }
}
