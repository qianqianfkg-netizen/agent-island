import Foundation

enum InstallLocationIssue: Equatable {
    case translocated
    case unstable(String)
}

struct InstallGuidance: Equatable {
    let title: String
    let message: String
    let openApplicationsTitle: String
    let openPrivacyTitle: String
    let exitTitle: String
}

enum InstallGuide {
    static let applicationsPath = "/Applications"
    static let userApplicationsPath = "~/Applications"
    // Fixed System Settings deep link (macOS 13+); the legacy link is only a fallback.
    static let privacySecurityLink = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Security"
    static let legacyPrivacySecurityLink = "x-apple.systempreferences:com.apple.preference.security"
    static let manualPrivacyPath = "系统设置 → 隐私与安全性"
    static let openApplicationsTitle = "打开应用程序文件夹"
    static let openPrivacyTitle = "打开隐私与安全性"
    static let exitTitle = "退出"

    static func guidance(for issue: InstallLocationIssue) -> InstallGuidance {
        let title: String
        let message: String
        let privacy = "如果 macOS 因未公证拦截打开：先确认来源可信，再到“\(manualPrivacyPath)”手动点“仍要打开”。本应用不会自动放行、清除隔离属性或绕过 Gatekeeper。"
        switch issue {
        case .translocated:
            title = "Agent Island 正在临时隔离路径运行"
            let body = """
            当前正从 macOS 的临时隔离路径（AppTranslocation）运行，这通常由下载隔离属性 com.apple.quarantine 触发，不一定代表文件不在“应用程序”里。
            • 若尚未放入“应用程序”：请用访达把 Agent Island.app 拖进 \(applicationsPath)（或 \(userApplicationsPath)）后重新打开。
            • 若已放在 \(applicationsPath)（例如通过终端或 AI 助手复制）：确认来源可信后，请按 INSTALL.md 处理隔离属性（在终端运行 xattr -dr com.apple.quarantine "\(applicationsPath)/Agent Island.app"，或在访达中重新拖放一次）后重开。
            """
            message = body + "\n\n" + privacy
        case .unstable(let path):
            title = "请先把 Agent Island 移到“应用程序”"
            let body = """
            当前从下载或临时目录运行：\(path)
            请用访达把解压出的 Agent Island.app 拖到“应用程序”（\(applicationsPath)），或当前用户的 \(userApplicationsPath)；然后退出这个临时副本，从安装位置重新打开。
            """
            message = body + "\n\n" + privacy
        }
        return InstallGuidance(title: title,
                               message: message,
                               openApplicationsTitle: openApplicationsTitle,
                               openPrivacyTitle: openPrivacyTitle,
                               exitTitle: exitTitle)
    }
}
