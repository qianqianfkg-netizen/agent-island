import Foundation
import CryptoKit

struct DSHPluginManifest: Equatable {
    let name: String
    let version: String
    let enginesDSH: String
}

struct DSHPluginIntegrity: Equatable {
    let directory: URL
    let manifest: DSHPluginManifest
    let files: [String]
    let digest: String
}

struct DSHBackup: Equatable {
    let pluginDirectory: URL
    let backupPaths: [String]
    let createdPaths: [String]
    let reusedPaths: [String]
    let skippedFiles: [String]

    var summary: String {
        var parts: [String] = []
        if !createdPaths.isEmpty { parts.append("新建备份：" + createdPaths.joined(separator: "、")) }
        if !reusedPaths.isEmpty { parts.append("复用已有同内容备份：" + reusedPaths.joined(separator: "、")) }
        if parts.isEmpty { return "没有现有 DSH 配置需要备份（未创建备份文件）" }
        return parts.joined(separator: "；")
    }
}

struct DSHPlan: Equatable {
    enum State: Equatable {
        case notInstalled
        case fresh(version: String)
        case existing(spec: String, installedVersion: String?)
    }
    let pluginPath: String
    let bundledVersion: String
    let state: State
    let configPath: String
    let integrity: DSHPluginIntegrity

    var stateDescription: String {
        switch state {
        case .notInstalled:
            return "未检测到 DSH 桌面应用或配置"
        case .fresh(let version):
            return "待安装随包插件 dsh-agent-island \(version)"
        case .existing(let spec, let installedVersion):
            if let installedVersion {
                if installedVersion == bundledVersion {
                    return "检测到已有 dsh-agent-island \(installedVersion)（与随包版本一致，仍需在 DSH 插件管理器中确认）"
                }
                return "检测到已有 dsh-agent-island \(installedVersion)，随包版本 \(bundledVersion)，需要更新"
            }
            return "检测到已有 dsh-agent-island（配置记录：\(spec)），版本未知，请在 DSH 插件管理器中确认或更新"
        }
    }

    var installSteps: String {
        switch state {
        case .notInstalled:
            return "下一步：先安装 DSH 桌面版；之后回到 Agent Island 菜单“管理 Agent → DSH → 安装/更新 DSH 插件…”按提示操作。当前未备份、未修改 DSH 配置，也未安装插件。"
        case .fresh:
            return "安装步骤：\n1. 打开 DSH 桌面端 → 插件管理器。\n2. 选择“添加插件 → 本地目录”（本地插件）。\n3. 选中上面的完整插件目录并确认。\n4. 重启 DSH 使插件生效。\n\n应用不会直接写入或改写 DSH 配置；完成 DSH 内确认前不算安装完成。"
        case .existing:
            return "更新步骤：\n1. 打开 DSH 桌面端 → 插件管理器。\n2. 找到已有 dsh-agent-island，先移除或选择更新本地插件。\n3. 重新选择上面的完整本地插件目录并确认。\n4. 在任务结束时完全退出并重新打开 DSH，使宿主重新加载插件。\n\n应用不会直接改写 DSH 配置或自动覆盖已有插件；完成 DSH 内确认前不算更新完成。"
        }
    }
}

enum DSHPlugin {
    static let directoryName = "dsh-agent-island"
    static let requiredFiles = [
        "package.json", "index.js", "cordis.patch.yml", "icon.svg", "README.md",
        "locale/zh.json", "locale/en.json",
    ]
    static let supportedEngines = "^0.3.0-rc.1 || ^0.4.0-rc.1"
    static let bundlePatch = "./cordis.patch.yml"

    private static func validVersion(_ version: String) -> Bool {
        guard !version.isEmpty, version.count <= 64 else { return false }
        let allowed = CharacterSet(charactersIn: "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz.-+")
        guard version.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        return version.unicodeScalars.contains(where: { CharacterSet.decimalDigits.contains($0) })
    }

    // Validate the bundled plugin without trusting symlinks or partial copies. The digest
    // covers every required file so the UI and CLI can report one concrete integrity result.
    static func validateBundled(resources: URL) throws -> DSHPluginIntegrity {
        let dir = resources.appendingPathComponent("integrations").appendingPathComponent(directoryName)
        let path = dir.path
        var info = stat()
        guard lstat(path, &info) == 0 else {
            throw SetupError("随包 DSH 插件目录缺失：\(path)。请重新获取完整的 Agent Island.app。")
        }
        guard info.st_mode & S_IFMT == S_IFDIR else {
            throw SetupError("随包 DSH 插件路径不是普通目录：\(path)。请重新获取完整的 Agent Island.app。")
        }
        guard let canonicalDir = Registry.canonicalPath(path),
              let canonicalResources = Registry.canonicalPath(resources.path),
              canonicalDir.hasPrefix(canonicalResources == "/" ? "/" : canonicalResources + "/") else {
            throw SetupError("随包 DSH 插件目录越界或无法解析：\(path)。请重新获取完整的 Agent Island.app。")
        }
        var digest = SHA256()
        var files: [String] = []
        let fm = FileManager.default
        for relative in requiredFiles {
            let file = dir.appendingPathComponent(relative)
            var fi = stat()
            guard lstat(file.path, &fi) == 0, fi.st_mode & S_IFMT == S_IFREG,
                  fi.st_size > 0, fi.st_size < 16_777_216,
                  let data = fm.contents(atPath: file.path) else {
                throw SetupError("随包 DSH 插件文件缺失、为空或不是普通文件：\(file.path)。请重新获取完整的 Agent Island.app。")
            }
            digest.update(data: Data(relative.utf8))
            digest.update(data: Data([0]))
            digest.update(data: data)
            files.append(relative)
        }
        let manifestURL = dir.appendingPathComponent("package.json")
        guard let data = fm.contents(atPath: manifestURL.path),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = object["name"] as? String, name == directoryName,
              let version = object["version"] as? String, validVersion(version),
              let engines = object["engines"] as? [String: Any], engines["dsh"] as? String == supportedEngines,
              let dsh = object["dsh"] as? [String: Any], let bundle = dsh["bundle"] as? [String: Any],
              bundle["patch"] as? String == bundlePatch,
              let platforms = bundle["platforms"] as? [String], platforms.contains("darwin") else {
            throw SetupError("随包 DSH 插件清单无效或不完整：\(manifestURL.path)。请重新获取完整的 Agent Island.app。")
        }
        guard let index = fm.contents(atPath: dir.appendingPathComponent("index.js").path),
              String(decoding: index, as: UTF8.self).contains("export function apply") else {
            throw SetupError("随包 DSH 插件入口不完整：\(dir.appendingPathComponent("index.js").path)。请重新获取完整的 Agent Island.app。")
        }
        let digestHex = digest.finalize().map { String(format: "%02x", $0) }.joined()
        return DSHPluginIntegrity(directory: dir,
                                  manifest: DSHPluginManifest(name: name, version: version, enginesDSH: supportedEngines),
                                  files: files, digest: digestHex)
    }

    // The plugin directory is a local path the user will add in DSH. Require the running app
    // to live in a stable Applications folder and the plugin to remain inside that app bundle.
    static func stableBundled(root: String, resources: URL, appURL: URL) throws -> DSHPluginIntegrity {
        let probe = Probe(root: root)
        if let message = probe.locationProblem(appURL) {
            throw SetupError(message + " DSH 插件目录必须位于稳定的应用位置，避免 DSH 之后找不到本地插件。")
        }
        if let message = probe.bundleProblem(appURL) {
            throw SetupError(message)
        }
        let integrity = try validateBundled(resources: resources)
        guard let app = Registry.canonicalPath(appURL.path),
              let plugin = Registry.canonicalPath(integrity.directory.path),
              plugin.hasPrefix(app + "/Contents/Resources/") else {
            throw SetupError("随包 DSH 插件不在当前应用包内，拒绝使用：\(integrity.directory.path)。请从“应用程序”中的 Agent Island.app 重试。")
        }
        return integrity
    }

    private static func installedVersion(root: String) -> String? {
        let fm = FileManager.default
        let path = root + "/.dsh/profiles/desktop/node_modules/\(directoryName)/package.json"
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == getuid(), info.st_size > 0, info.st_size < 1_048_576,
              let base = Registry.canonicalPath(root),
              let parent = Registry.canonicalPath((path as NSString).deletingLastPathComponent),
              parent.hasPrefix(base == "/" ? "/" : base + "/"),
              let data = fm.contents(atPath: path),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = object["version"] as? String, validVersion(version) else { return nil }
        return version
    }

    static func plan(root: String, resources: URL, appURL: URL, dshAppURL: URL? = nil) throws -> DSHPlan {
        let integrity = try stableBundled(root: root, resources: resources, appURL: appURL)
        let registry = Registry(root: root, resources: resources)
        let spec = try registry.dshDependency()
        let installed = registry.installed(.dsh) || dshAppURL != nil
        let state: DSHPlan.State
        if !installed && spec == nil {
            state = .notInstalled
        } else if let spec {
            state = .existing(spec: spec, installedVersion: installedVersion(root: root))
        } else {
            state = .fresh(version: integrity.manifest.version)
        }
        return DSHPlan(pluginPath: integrity.directory.path,
                       bundledVersion: integrity.manifest.version,
                       state: state,
                       configPath: registry.config(.dsh).path,
                       integrity: integrity)
    }
}
