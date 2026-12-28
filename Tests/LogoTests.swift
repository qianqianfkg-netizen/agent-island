import AppKit
import Shared

@MainActor func testLogos() {
    for agent in Agent.allCases {
        let image = agentLogo(agent.rawValue)
        precondition(image?.isValid == true, agent.rawValue)
        check(image?.isTemplate, !isOfficialColorLogo(agent))
    }
    for agent in [Agent.doubao, .workbuddy] {
        let fallback = officialFallbackLogo(agent)
        precondition(fallback?.isValid == true, "missing official fallback icon: \(agent.rawValue)")
        check(fallback?.isTemplate, false)
    }
    for file in ["doubao.png", "workbuddy.svg", "SOURCES.md"] {
        precondition(FileManager.default.fileExists(atPath: FileManager.default.currentDirectoryPath + "/Resources/AgentIcons/" + file), file)
    }
}
