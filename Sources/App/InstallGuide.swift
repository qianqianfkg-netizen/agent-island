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
        let location: String
        switch issue {
        case .translocated:
            location = "当前从系统临时隔离位置（AppTranslocation）运行，这是安装位置问题，不是安全拦截。"
        case .unstable(let path):
            location = "当前从下载或临时目录运行：\(path)\n这是安装位置问题，不是安全拦截。"
        }
        let move = "请把解压出的 Agent Island.app 拖到“应用程序”（\(applicationsPath)），或当前用户的 \(userApplicationsPath)；然后退出这个临时副本，从安装位置重新打开。"
        let privacy = "如果 macOS 因未公证拦截打开：先确认来源可信，再到“\(manualPrivacyPath)”手动点“仍要打开”。本应用不会自动放行、清除隔离属性或绕过 Gatekeeper。"
        return InstallGuidance(title: "请先把 Agent Island 移到“应用程序”",
                               message: location + "\n" + move + "\n\n" + privacy,
                               openApplicationsTitle: openApplicationsTitle,
                               openPrivacyTitle: openPrivacyTitle,
                               exitTitle: exitTitle)
    }
}
