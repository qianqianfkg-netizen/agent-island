import Foundation
import Shared

// Shared host/application matching used by focus tracking and card-to-app activation.
// Kept platform-neutral so the isolated Swift assertions cover the same decisions as AppKit.
enum HostMatch {
    static func normalize(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text.hasSuffix(".app") { text.removeLast(4) }
        return String(text.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    static func appAliases(bundleID: String?, localizedName: String?, bundleName: String?,
                           displayName: String?, executableName: String?, extra: [String] = []) -> Set<String> {
        var values = Set<String>()
        func add(_ raw: String?) {
            guard let raw else { return }
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !value.isEmpty { values.insert(value) }
        }
        add(bundleID)
        add(localizedName)
        add(bundleName)
        add(displayName)
        add(executableName)
        for item in extra { add(item) }
        return values
    }

    static func host(_ host: String, matches aliases: Set<String>) -> Bool {
        let raw = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !raw.isEmpty else { return false }
        if aliases.contains(raw) { return true }
        let normalized = normalize(host)
        guard !normalized.isEmpty else { return false }
        return aliases.contains { normalize($0) == normalized }
    }

    static func isAgentApplication(_ agent: Agent, bundleID: String?, aliases: Set<String>) -> Bool {
        if let id = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !id.isEmpty,
           agent.bundleIDs.contains(where: { $0.lowercased() == id }) { return true }
        let appNames = Set(aliases.map(normalize).filter { !$0.isEmpty })
        return (agent.bundleIDs + agent.appNames).contains { !$0.isEmpty && appNames.contains(normalize($0)) }
    }

    // Terminal and IDE hosts keep their own identity even when a desktop application
    // for the same Agent exists. Prevents a CLI task in Terminal from being cleared when
    // the user switches to that Agent's desktop app.
    private static let terminalHosts: Set<String> = [
        "terminal", "comappleterminal", "appleterminal",
        "iterm", "itermapp", "iterm2", "comgooglecodeiterm2",
        "wezterm", "comgithubwezwezterm",
        "ghostty", "commitchellhghostty",
        "vscode", "commicrosoftvscode", "visualstudiocode",
        "warp", "warpterminal", "devwarpwarpstable",
        "kitty", "netkovidgoyalkitty",
        "xcode", "comappledtxcode"
    ]

    static func isTerminalHost(_ host: String) -> Bool {
        let value = normalize(host)
        return !value.isEmpty && terminalHosts.contains(value)
    }

    static func isKnownOtherHost(_ host: String, excluding agent: Agent) -> Bool {
        if isTerminalHost(host) { return true }
        let value = normalize(host)
        guard !value.isEmpty else { return false }
        return Agent.allCases.contains { other in
            other != agent && (other.bundleIDs + other.appNames).contains { normalize($0) == value }
        }
    }
}

enum FocusActivation {
    enum FollowUp: Equatable {
        case archive
        case openApplication
        case stop
    }

    // After the first activation request has had time to settle, decide whether the
    // clicked card can be archived directly, needs the OpenConfiguration fallback,
    // or must stop. If the user switched to another application while activation was
    // pending, never steal focus back with a delayed openApplication.
    static func followUp(targetActive: Bool, targetTerminated: Bool, hasBundleURL: Bool,
                         targetPID: Int32?, clickedFrontPID: Int32?, currentFrontPID: Int32?,
                         islandPID: Int32? = nil) -> FollowUp {
        if targetActive || (targetPID != nil && currentFrontPID == targetPID) { return .archive }
        if targetTerminated || !hasBundleURL { return .stop }
        if let current = currentFrontPID {
            if current == clickedFrontPID || current == islandPID { return .openApplication }
            return .stop
        }
        return clickedFrontPID == nil ? .openApplication : .stop
    }

    static func isActive(_ appIsActive: Bool, frontmostBundleID: String?, targetBundleID: String?) -> Bool {
        if appIsActive { return true }
        guard let frontmostBundleID, let targetBundleID else { return false }
        return frontmostBundleID.caseInsensitiveCompare(targetBundleID) == .orderedSame
    }
}
