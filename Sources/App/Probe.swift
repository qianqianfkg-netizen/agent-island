import Foundation

enum ProbeState: Equatable {
    case ready
    case missing
    case wrongLocation(String)
    case damaged(String)
    case conflict(String)
}

// Native hook helper lives at ~/.notch-island/bin/notch-island-hook. The app creates it
// only from an explicit menu confirmation and only while running from a stable app folder.
// Existing unknown files, directories and symlinks are never followed or overwritten.
struct Probe {
    let root: String
    private let fm = FileManager.default
    static let helperSuffix = "/Contents/Helpers/notch-island-hook"

    init(root: String) { self.root = root }

    var islandDir: String { root + "/.notch-island" }
    var binDir: String { islandDir + "/bin" }
    var link: URL { URL(fileURLWithPath: binDir + "/notch-island-hook") }

    private static func appPath(forHelper helper: String) -> String? {
        guard helper.hasSuffix(helperSuffix) else { return nil }
        let app = String(helper.dropLast(helperSuffix.count))
        return app.isEmpty ? nil : app
    }

    private func resolved(_ app: URL) -> String {
        Registry.canonicalPath(app.path) ?? app.standardizedFileURL.path
    }

    private func stableParents() -> [String] {
        [Registry.canonicalPath(root + "/Applications"), Registry.canonicalPath("/Applications")].compactMap { $0 }
    }

    func installIssue(app: URL) -> InstallLocationIssue? {
        let raw = app.standardizedFileURL.path
        let path = resolved(app)
        let parent = (path as NSString).deletingLastPathComponent
        if stableParents().contains(parent) { return nil }
        if raw.contains("/AppTranslocation/") || path.contains("/AppTranslocation/") {
            return .translocated
        }
        return .unstable(raw)
    }

    func locationProblem(_ app: URL) -> String? {
        guard let issue = installIssue(app: app) else { return nil }
        switch issue {
        case .translocated:
            return "检测到 Agent Island 正从系统临时隔离位置（AppTranslocation）运行，未创建或修改探针。这通常由下载隔离属性 com.apple.quarantine 触发：若尚未放入“应用程序”，请用访达将 Agent Island.app 拖到 /Applications（或 ~/Applications）；若已在 /Applications，确认来源可信后请按 INSTALL.md 清除 com.apple.quarantine 隔离属性，再重新打开并接入。"
        case .unstable(let raw):
            return "Agent Island 当前位于 \(raw)，不是稳定应用目录。请退出应用，将 Agent Island.app 拖到“应用程序”文件夹（/Applications）或 ~/Applications 后重新打开，再接入 Agent；不会从临时或解压目录创建指向临时应用的探针。"
        }
    }

    // Only GUI normal launches from an app bundle need the first-run guidance;
    // CLI commands, tests and raw development binaries keep their existing flow.
    func launchGuidance(app: URL, isBundle: Bool, isTest: Bool) -> InstallGuidance? {
        guard isBundle, !isTest, let issue = installIssue(app: app) else { return nil }
        return InstallGuide.guidance(for: issue)
    }

    func bundleProblem(_ app: URL) -> String? {
        let path = resolved(app)
        let plist = path + "/Contents/Info.plist"
        guard let data = fm.contents(atPath: plist),
              let object = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              object["CFBundleIdentifier"] as? String == "local.agent-island" else {
            return "当前不是有效的 Agent Island 应用包，未创建或修改探针：\(path)"
        }
        let helper = path + Self.helperSuffix
        var info = stat()
        guard lstat(helper, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o111 != 0 else {
            return "应用包内缺少可执行的原生探针：\(helper)。请重新获取完整的 Agent Island.app。"
        }
        return nil
    }

    private func validManagedApp(_ path: String) -> Bool {
        let app = URL(fileURLWithPath: path)
        guard locationProblem(app) == nil else { return false }
        return bundleProblem(app) == nil
    }

    private func directoryProblem() -> ProbeState? {
        for path in [islandDir, binDir] {
            var info = stat()
            if lstat(path, &info) == 0 {
                if info.st_mode & S_IFMT == S_IFLNK {
                    return .conflict("检测到路径是符号链接，未写入或覆盖：\(path)。请先自行备份并移走该链接后重试。")
                }
                if info.st_mode & S_IFMT != S_IFDIR {
                    return .conflict("检测到同名路径不是目录，未覆盖：\(path)。请先自行备份并移走该文件后重试。")
                }
            } else if errno != ENOENT {
                return .conflict("无法检查路径，未写入：\(path)")
            }
        }
        return nil
    }

    func inspect(app: URL) -> ProbeState {
        if let message = locationProblem(app) { return .wrongLocation(message) }
        if let message = bundleProblem(app) { return .damaged(message) }
        if let problem = directoryProblem() { return problem }

        let linkPath = link.path
        let currentHelper = resolved(app) + Self.helperSuffix
        var info = stat()
        if lstat(linkPath, &info) != 0 {
            return errno == ENOENT ? .missing : .conflict("无法检查现有探针，未覆盖：\(linkPath)")
        }
        let type = info.st_mode & S_IFMT
        if type == S_IFLNK {
            guard let target = try? fm.destinationOfSymbolicLink(atPath: linkPath) else {
                return .damaged("无法读取现有探针链接，未覆盖：\(linkPath)")
            }
            if target == currentHelper { return .ready }
            if target.hasPrefix("/"), let targetApp = Self.appPath(forHelper: target), validManagedApp(targetApp) {
                return .ready
            }
            if let targetApp = Self.appPath(forHelper: target) {
                if target.contains("/AppTranslocation/") || target.hasPrefix("/tmp/") || target.hasPrefix("/private/tmp/") {
                    return .damaged("现有探针链接指向临时或已失效的应用，未自动覆盖：\(linkPath) → \(target)。请退出应用，将 Agent Island.app 移到“应用程序”文件夹后重新打开；如仍提示，请先备份并移走该链接再重试。")
                }
                let targetURL = URL(fileURLWithPath: targetApp)
                if target.hasPrefix("/"), locationProblem(targetURL) == nil {
                    return .damaged("现有探针链接已损坏或指向不可用的应用，未自动覆盖：\(linkPath) → \(target)。请先备份并移走该链接，或从“应用程序”中的 Agent Island 重新接入。")
                }
                if target.hasPrefix("/"), bundleProblem(targetURL) == nil {
                    return .damaged("现有探针链接指向非稳定位置的应用，未自动覆盖：\(linkPath) → \(target)。请退出应用，将 Agent Island.app 移到“应用程序”文件夹后重新打开；如仍提示，请先备份并移走该链接再重试。")
                }
            }
            return .conflict("检测到同名链接指向未知位置，未覆盖：\(linkPath) → \(target)。请先自行备份并移走该链接后重试。")
        }
        if type == S_IFREG {
            if let data = fm.contents(atPath: linkPath), let bundled = fm.contents(atPath: currentHelper),
               data == bundled, info.st_mode & 0o111 != 0 {
                return .ready
            }
            if info.st_mode & 0o111 == 0 {
                return .damaged("现有探针文件不可执行，未覆盖：\(linkPath)。请先备份并移走该文件后重试。")
            }
            return .conflict("检测到同名探针文件，无法确认归属，未覆盖：\(linkPath)。请先自行备份并移走该文件后重试。")
        }
        return .conflict("同名路径不是探针文件或链接，未覆盖：\(linkPath)。请先自行备份并移走后再试。")
    }

    private func createDirectories() throws {
        for path in [islandDir, binDir] {
            var info = stat()
            if lstat(path, &info) == 0 {
                guard info.st_mode & S_IFMT == S_IFDIR else {
                    throw SetupError("检测到同名路径不是目录，未覆盖：\(path)")
                }
                continue
            }
            guard errno == ENOENT else { throw SetupError("无法检查路径：\(path)") }
            if mkdir(path, 0o700) != 0 {
                if errno == EEXIST, lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR { continue }
                throw SetupError("无法创建目录：\(path)（\(String(cString: strerror(errno)))）")
            }
        }
    }

    @discardableResult
    func ensure(app: URL) throws -> Bool {
        switch inspect(app: app) {
        case .ready: return false
        case .missing: break
        case .wrongLocation(let message), .damaged(let message), .conflict(let message):
            throw SetupError(message)
        }
        try createDirectories()
        let helper = resolved(app) + Self.helperSuffix
        if symlink(helper, link.path) != 0 {
            if errno == EEXIST {
                switch inspect(app: app) {
                case .ready: return false
                case .missing:
                    throw SetupError("安装原生探针失败：\(link.path) 状态发生变化，请重试。")
                case .wrongLocation(let message), .damaged(let message), .conflict(let message):
                    throw SetupError(message)
                }
            }
            throw SetupError("安装原生探针失败：\(link.path)（\(String(cString: strerror(errno)))）")
        }
        guard case .ready = inspect(app: app) else {
            throw SetupError("原生探针安装后校验失败：\(link.path)")
        }
        return true
    }

    @discardableResult
    func removeIfOwned(app: URL) -> Bool {
        // Never follow a symlinked state/bin ancestor into a backup directory.
        guard directoryProblem() == nil else { return false }
        let currentHelper = resolved(app) + Self.helperSuffix
        var info = stat()
        guard lstat(link.path, &info) == 0, info.st_mode & S_IFMT == S_IFLNK,
              let target = try? fm.destinationOfSymbolicLink(atPath: link.path),
              target == currentHelper else { return false }
        guard unlink(link.path) == 0 else { return false }
        rmdir(binDir)
        return true
    }
}
