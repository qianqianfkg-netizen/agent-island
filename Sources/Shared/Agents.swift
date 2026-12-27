import Foundation

package enum Agent: String, Codable, CaseIterable {
    case dsh, antigravity, claude, codex, cursor, gemini, copilot, opencode, pi, doubao, workbuddy

    package var name: String {
        switch self {
        case .dsh: "DeepSeek Harness"
        case .antigravity: "Antigravity"
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Gemini CLI"
        case .cursor: "Cursor"
        case .copilot: "GitHub Copilot CLI"
        case .opencode: "OpenCode"
        case .pi: "Pi"
        case .doubao: "豆包工作"
        case .workbuddy: "WorkBuddy"
        }
    }
}

package struct Event: Codable {
    package enum Kind: String, Codable {
        case session_start, working, tool_start, tool_end, pending, done, error, session_end
    }
    package var v = 1
    package var agent: Agent
    package var session_id: String
    package var event: Kind
    package var workspace: String?
    package var title: String?
    package var tool: String?
    package var summary: String?
    package var pid: Int32?
    package var host_app: String?
    package var terminal_target: String?
    package var ts: Int64?
    package var call_id: String?
    // True only when a Pi extension explicitly observes ctx.mode === "rpc".
    package var background: Bool?

    package init(agent: Agent, id: String, event: Kind) {
        self.agent = agent
        self.session_id = id
        self.event = event
        ts = Int64(Date().timeIntervalSince1970 * 1000)
    }

    package var key: String {
        let prefix = agent.rawValue + ":"
        return session_id.hasPrefix(prefix) ? session_id : prefix + session_id
    }
}

package func short(_ value: String?) -> String? {
    guard let text = value?.prefix(80).split(whereSeparator: { $0.isNewline }).first else { return nil }
    return String(text)
}
