import AppKit

import Shared

// DSH (DeepSeek), Antigravity and Codex: https://github.com/lobehub/lobe-icons
// @lobehub/icons-static-svg 1.107.0 (MIT). Others: Simple Icons 16.35.0 (CC0).
// Doubao Work and WorkBuddy use the real official app icon from NSWorkspace when installed;
// otherwise bundled official static artwork from the vendor sites (see Resources/AgentIcons/SOURCES.md).
// No network access is ever performed at runtime. Brand marks belong to their owners.
private let logoSVGs: [String: String] = [
    "antigravity": #"<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path fill-rule="evenodd" d="M21.751 22.607c1.34 1.005 3.35.335 1.508-1.508C17.73 15.74 18.904 1 12.037 1 5.17 1 6.342 15.74.815 21.1c-2.01 2.009.167 2.511 1.507 1.506 5.192-3.517 4.857-9.714 9.715-9.714 4.857 0 4.522 6.197 9.714 9.715z"/></svg>"#,
    "dsh": #"<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path fill-rule="evenodd" d="M23.748 4.482c-.254-.124-.364.113-.512.234-.051.039-.094.09-.137.136-.372.397-.806.657-1.373.626-.829-.046-1.537.214-2.163.848-.133-.782-.575-1.248-1.247-1.548-.352-.156-.708-.311-.955-.65-.172-.241-.219-.51-.305-.774-.055-.16-.11-.323-.293-.35-.2-.031-.278.136-.356.276-.313.572-.434 1.202-.422 1.84.027 1.436.633 2.58 1.838 3.393.137.093.172.187.129.323-.082.28-.18.552-.266.833-.055.179-.137.217-.329.14a5.526 5.526 0 0 1 -1.736-1.18c-.857-.828-1.631-1.742-2.597-2.458a11.365 11.365 0 0 0 -.689-.471c-.985-.957.13-1.743.388-1.836.27-.098.093-.432-.779-.428-.872.004-1.67.295-2.687.684a3.055 3.055 0 0 1 -.465.137 9.597 9.597 0 0 0 -2.883-.102c-1.885.21-3.39 1.102-4.497 2.623C.082 8.606-.231 10.684.152 12.85c.403 2.284 1.569 4.175 3.36 5.653 1.858 1.533 3.997 2.284 6.438 2.14 1.482-.085 3.133-.284 4.994-1.86.47.234.962.327 1.78.397.63.059 1.236-.03 1.705-.128.735-.156.684-.837.419-.961-2.155-1.004-1.682-.595-2.113-.926 1.096-1.296 2.746-2.642 3.392-7.003.05-.347.007-.565 0-.845-.004-.17.035-.237.23-.256a4.173 4.173 0 0 0 1.545-.475c1.396-.763 1.96-2.015 2.093-3.517.02-.23-.004-.467-.247-.588zM11.581 18c-2.089-1.642-3.102-2.183-3.52-2.16-.392.024-.321.471-.235.763.09.288.207.486.371.739.114.167.192.416-.113.603-.673.416-1.842-.14-1.897-.167-1.361-.802-2.5-1.86-3.301-3.307-.774-1.393-1.224-2.887-1.298-4.482-.02-.386.093-.522.477-.592a4.696 4.696 0 0 1 1.529-.039c2.132.312 3.946 1.265 5.468 2.774.868.86 1.525 1.887 2.202 2.891.72 1.066 1.494 2.082 2.48 2.914.348.292.625.514.891.677-.802.09-2.14.11-3.054-.614zm1-6.44a.306.306 0 0 1 .415-.287.302.302 0 0 1 .2.288.306.306 0 0 1 -.31.307.303.303 0 0 1 -.304-.308zm3.11 1.596c-.2.081-.399.151-.59.16a1.245 1.245 0 0 1 -.798-.254c-.274-.23-.47-.358-.552-.758a1.73 1.73 0 0 1 .016-.588c.07-.327-.008-.537-.239-.727-.187-.156-.426-.199-.688-.199a.559.559 0 0 1 -.254-.078c-.11-.054-.2-.19-.114-.358.028-.054.16-.186.192-.21.356-.202.767-.136 1.146.016.352.144.618.408 1.001.782.391.451.462.576.685.914.176.265.336.537.445.848.067.195-.019.354-.25.452z"/></svg>"#,
    "codex": #"<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path fill-rule="evenodd" d="M8.086.457a6.105 6.105 0 0 1 3.046-.415c1.333.153 2.521.72 3.564 1.7a.117.117 0 0 0 .107.029c1.408-.346 2.762-.224 4.061.366l.063.03.154.076c1.357.703 2.33 1.77 2.918 3.198.278.679.418 1.388.421 2.126a5.655 5.655 0 0 1 -.18 1.631.167.167 0 0 0 .04.155 5.982 5.982 0 0 1 1.578 2.891c.385 1.901-.01 3.615-1.183 5.14l-.182.22a6.063 6.063 0 0 1 -2.934 1.851.162.162 0 0 0 -.108.102c-.255.736-.511 1.364-.987 1.992-1.199 1.582-2.962 2.462-4.948 2.451-1.583-.008-2.986-.587-4.21-1.736a.145.145 0 0 0 -.14-.032c-.518.167-1.04.191-1.604.185a5.924 5.924 0 0 1 -2.595-.622 6.058 6.058 0 0 1 -2.146-1.781c-.203-.269-.404-.522-.551-.821a7.74 7.74 0 0 1 -.495-1.283 6.11 6.11 0 0 1 -.017-3.064.166.166 0 0 0 .008-.074.115.115 0 0 0 -.037-.064 5.958 5.958 0 0 1 -1.38-2.202 5.196 5.196 0 0 1 -.333-1.589 6.915 6.915 0 0 1 .188-2.132c.45-1.484 1.309-2.648 2.577-3.493.282-.188.55-.334.802-.438.286-.12.573-.22.861-.304a.129.129 0 0 0 .087-.087A6.016 6.016 0 0 1 5.635 2.31C6.315 1.464 7.132.846 8.086.457zm-.804 7.85a.848.848 0 0 0 -1.473.842l1.694 2.965-1.688 2.848a.849.849 0 0 0 1.46.864l1.94-3.272a.849.849 0 0 0 .007-.854l-1.94-3.393zm5.446 6.24a.849.849 0 0 0 0 1.695h4.848a.849.849 0 0 0 0-1.696h-4.848z"/></svg>"#,
    "gemini": #"<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path d="M11.04 19.32Q12 21.51 12 24q0-2.49.93-4.68.96-2.19 2.58-3.81t3.81-2.55Q21.51 12 24 12q-2.49 0-4.68-.93a12.3 12.3 0 0 1-3.81-2.58 12.3 12.3 0 0 1-2.58-3.81Q12 2.49 12 0q0 2.49-.96 4.68-.93 2.19-2.55 3.81a12.3 12.3 0 0 1-3.81 2.58Q2.49 12 0 12q2.49 0 4.68.96 2.19.93 3.81 2.55t2.55 3.81"/></svg>"#,
    "copilot": #"<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path d="M23.922 16.997C23.061 18.492 18.063 22.02 12 22.02 5.937 22.02.939 18.492.078 16.997A.641.641 0 0 1 0 16.741v-2.869a.883.883 0 0 1 .053-.22c.372-.935 1.347-2.292 2.605-2.656.167-.429.414-1.055.644-1.517a10.098 10.098 0 0 1-.052-1.086c0-1.331.282-2.499 1.132-3.368.397-.406.89-.717 1.474-.952C7.255 2.937 9.248 1.98 11.978 1.98c2.731 0 4.767.957 6.166 2.093.584.235 1.077.546 1.474.952.85.869 1.132 2.037 1.132 3.368 0 .368-.014.733-.052 1.086.23.462.477 1.088.644 1.517 1.258.364 2.233 1.721 2.605 2.656a.841.841 0 0 1 .053.22v2.869a.641.641 0 0 1-.078.256Zm-11.75-5.992h-.344a4.359 4.359 0 0 1-.355.508c-.77.947-1.918 1.492-3.508 1.492-1.725 0-2.989-.359-3.782-1.259a2.137 2.137 0 0 1-.085-.104L4 11.746v6.585c1.435.779 4.514 2.179 8 2.179 3.486 0 6.565-1.4 8-2.179v-6.585l-.098-.104s-.033.045-.085.104c-.793.9-2.057 1.259-3.782 1.259-1.59 0-2.738-.545-3.508-1.492a4.359 4.359 0 0 1-.355-.508Zm2.328 3.25c.549 0 1 .451 1 1v2c0 .549-.451 1-1 1-.549 0-1-.451-1-1v-2c0-.549.451-1 1-1Zm-5 0c.549 0 1 .451 1 1v2c0 .549-.451 1-1 1-.549 0-1-.451-1-1v-2c0-.549.451-1 1-1Zm3.313-6.185c.136 1.057.403 1.913.878 2.497.442.544 1.134.938 2.344.938 1.573 0 2.292-.337 2.657-.751.384-.435.558-1.15.558-2.361 0-1.14-.243-1.847-.705-2.319-.477-.488-1.319-.862-2.824-1.025-1.487-.161-2.192.138-2.533.529-.269.307-.437.808-.438 1.578v.021c0 .265.021.562.063.893Zm-1.626 0c.042-.331.063-.628.063-.894v-.02c-.001-.77-.169-1.271-.438-1.578-.341-.391-1.046-.69-2.533-.529-1.505.163-2.347.537-2.824 1.025-.462.472-.705 1.179-.705 2.319 0 1.211.175 1.926.558 2.361.365.414 1.084.751 2.657.751 1.21 0 1.902-.394 2.344-.938.475-.584.742-1.44.878-2.497Z"/></svg>"#,
    "cursor": #"<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path d="M11.503.131 1.891 5.678a.84.84 0 0 0-.42.726v11.188c0 .3.162.575.42.724l9.609 5.55a1 1 0 0 0 .998 0l9.61-5.55a.84.84 0 0 0 .42-.724V6.404a.84.84 0 0 0-.42-.726L12.497.131a1.01 1.01 0 0 0-.996 0M2.657 6.338h18.55c.263 0 .43.287.297.515L12.23 22.918c-.062.107-.229.064-.229-.06V12.335a.59.59 0 0 0-.295-.51l-9.11-5.257c-.109-.063-.064-.23.061-.23"/></svg>"#,
    "claude": #"<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path d="m4.7144 15.9555 4.7174-2.6471.079-.2307-.079-.1275h-.2307l-.7893-.0486-2.6956-.0729-2.3375-.0971-2.2646-.1214-.5707-.1215-.5343-.7042.0546-.3522.4797-.3218.686.0608 1.5179.1032 2.2767.1578 1.6514.0972 2.4468.255h.3886l.0546-.1579-.1336-.0971-.1032-.0972L6.973 9.8356l-2.55-1.6879-1.3356-.9714-.7225-.4918-.3643-.4614-.1578-1.0078.6557-.7225.8803.0607.2246.0607.8925.686 1.9064 1.4754 2.4893 1.8336.3643.3035.1457-.1032.0182-.0728-.164-.2733-1.3539-2.4467-1.445-2.4893-.6435-1.032-.17-.6194c-.0607-.255-.1032-.4674-.1032-.7285L6.287.1335 6.6997 0l.9957.1336.419.3642.6192 1.4147 1.0018 2.2282 1.5543 3.0296.4553.8985.2429.8318.091.255h.1579v-.1457l.1275-1.706.2368-2.0947.2307-2.6957.0789-.7589.3764-.9107.7468-.4918.5828.2793.4797.686-.0668.4433-.2853 1.8517-.5586 2.9021-.3643 1.9429h.2125l.2429-.2429.9835-1.3053 1.6514-2.0643.7286-.8196.85-.9046.5464-.4311h1.0321l.759 1.1293-.34 1.1657-1.0625 1.3478-.8804 1.1414-1.2628 1.7-.7893 1.36.0729.1093.1882-.0183 2.8535-.607 1.5421-.2794 1.8396-.3157.8318.3886.091.3946-.3278.8075-1.967.4857-2.3072.4614-3.4364.8136-.0425.0304.0486.0607 1.5482.1457.6618.0364h1.621l3.0175.2247.7892.522.4736.6376-.079.4857-1.2142.6193-1.6393-.3886-3.825-.9107-1.3113-.3279h-.1822v.1093l1.0929 1.0686 2.0035 1.8092 2.5075 2.3314.1275.5768-.3218.4554-.34-.0486-2.2039-1.6575-.85-.7468-1.9246-1.621h-.1275v.17l.4432.6496 2.3436 3.5214.1214 1.0807-.17.3521-.6071.2125-.6679-.1214-1.3721-1.9246L14.38 17.959l-1.1414-1.9428-.1397.079-.674 7.2552-.3156.3703-.7286.2793-.6071-.4614-.3218-.7468.3218-1.4753.3886-1.9246.3157-1.53.2853-1.9004.17-.6314-.0121-.0425-.1397.0182-1.4328 1.9672-2.1796 2.9446-1.7243 1.8456-.4128.164-.7164-.3704.0667-.6618.4008-.5889 2.386-3.0357 1.4389-1.882.929-1.0868-.0062-.1579h-.0546l-6.3385 4.1164-1.1293.1457-.4857-.4554.0608-.7467.2307-.2429 1.9064-1.3114Z"/></svg>"#,
    "opencode": #"<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path d="M22 24H2V0h20zM17 4.8H7v14.4h10z"/></svg>"#,
    "pi": ##"<svg viewBox="165.29 165.29 469.43 469.43" xmlns="http://www.w3.org/2000/svg"><path fill="#F09082" d="M165.29 165.29H517.36V400H400V282.65H165.29Z"/><path fill="#4D9ABF" d="M165.29 282.65H282.65V400H400V517.36H282.65V634.72H165.29Z"/><path fill="#F1BE58" d="M517.36 400H634.72V634.72H517.36Z"/></svg>"##,
]

private struct OfficialLogoSpec {
    let bundles: [String]
    let appNames: [String]
    let fallback: String
}

private let officialLogos: [Agent: OfficialLogoSpec] = [
    .doubao: OfficialLogoSpec(bundles: ["com.work.pc.doubao"], appNames: ["DoubaoWork"], fallback: "doubao.png"),
    .workbuddy: OfficialLogoSpec(bundles: ["com.tencent.workbuddy.mac", "com.workbuddy.workbuddy"], appNames: ["WorkBuddy"], fallback: "workbuddy.svg"),
]

@MainActor private var logoCache: [String: NSImage?] = [:]
@MainActor private var officialAppIconCache: [String: NSImage] = [:]
@MainActor private var fallbackLogoCache: [String: NSImage?] = [:]

private func appBundleID(_ path: String) -> String? {
    let plist = path + "/Contents/Info.plist"
    guard let data = FileManager.default.contents(atPath: plist),
          let object = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
    return object["CFBundleIdentifier"] as? String
}

@MainActor private func hostApplicationURL(_ spec: OfficialLogoSpec) -> URL? {
    let workspace = NSWorkspace.shared
    if let running = workspace.runningApplications.first(where: {
        !$0.isTerminated && ($0.bundleIdentifier.map { spec.bundles.contains($0) } ?? false)
    }), let url = running.bundleURL {
        return url
    }
    for id in spec.bundles {
        if let url = workspace.urlForApplication(withBundleIdentifier: id) { return url }
    }
    for base in [home + "/Applications", "/Applications"] {
        for name in spec.appNames {
            let path = base + "/" + name + ".app"
            if let id = appBundleID(path), spec.bundles.contains(id) { return URL(fileURLWithPath: path) }
        }
    }
    return nil
}

@MainActor func officialAppIcon(_ agent: Agent) -> NSImage? {
    guard let spec = officialLogos[agent] else { return nil }
    if let cached = officialAppIconCache[agent.rawValue] { return cached }
    guard let url = hostApplicationURL(spec) else { return nil }
    guard let icon = NSWorkspace.shared.icon(forFile: url.path).copy() as? NSImage, icon.isValid else { return nil }
    icon.isTemplate = false
    officialAppIconCache[agent.rawValue] = icon
    return icon
}

// Bundled vendor artwork is used only as an offline fallback until an installed host
// supplies its real App icon. It is deliberately not cached in officialAppIconCache,
// so launching/installing the host later upgrades the displayed icon on the next lookup.
@MainActor func officialFallbackLogo(_ agent: Agent) -> NSImage? {
    guard let spec = officialLogos[agent] else { return nil }
    if let cached = fallbackLogoCache[agent.rawValue] { return cached }
    var candidates: [String] = []
    if let resources = Bundle.main.resourceURL {
        candidates.append(resources.appendingPathComponent("AgentIcons/" + spec.fallback).path)
        candidates.append(resources.appendingPathComponent("Resources/AgentIcons/" + spec.fallback).path)
    }
    if let executable = Bundle.main.executableURL {
        candidates.append(executable.deletingLastPathComponent().appendingPathComponent("Resources/AgentIcons/" + spec.fallback).path)
    }
    candidates.append(FileManager.default.currentDirectoryPath + "/Resources/AgentIcons/" + spec.fallback)
    var image: NSImage?
    for path in candidates where FileManager.default.fileExists(atPath: path) {
        if let loaded = NSImage(contentsOfFile: path), loaded.isValid {
            loaded.isTemplate = false
            image = loaded
            break
        }
    }
    fallbackLogoCache[agent.rawValue] = .some(image)
    return image
}

@MainActor func isOfficialColorLogo(_ agent: Agent) -> Bool {
    agent == .doubao || agent == .workbuddy || agent == .pi
}

// The agent's mark. Official color icons keep their original rendering; other marks are
// template images tinted by the view, or nil when there is none.
@MainActor func agentLogo(_ agent: String) -> NSImage? {
    if let known = Agent(rawValue: agent), officialLogos[known] != nil {
        if let actual = officialAppIcon(known) { return actual }
        return officialFallbackLogo(known)
    }
    if let cached = logoCache[agent] { return cached }
    let image = logoSVGs[agent].flatMap { NSImage(data: Data($0.utf8)) }
    let color = Agent(rawValue: agent).map(isOfficialColorLogo) ?? false
    image?.isTemplate = !color
    logoCache[agent] = .some(image)
    return image
}
