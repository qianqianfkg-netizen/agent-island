import Foundation
import Shared

private struct FakeRunningApp {
    let id: String
    let aliases: Set<String>
}

private func makeFakeHostApp(_ path: String, bundleID: String, executable: String, spawnable: Bool = false) throws -> URL {
    let fm = FileManager.default
    let macos = path + "/Contents/MacOS"
    try fm.createDirectory(atPath: macos, withIntermediateDirectories: true)
    let plist = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict>
    <key>CFBundleIdentifier</key><string>\(bundleID)</string>
    <key>CFBundleExecutable</key><string>\(executable)</string>
    <key>CFBundleName</key><string>\(executable)</string>
    </dict></plist>
    """
    try Data(plist.utf8).write(to: URL(fileURLWithPath: path + "/Contents/Info.plist"))
    let binary = macos + "/" + executable
    if spawnable {
        // Compile a tiny native binary and ad-hoc sign the bundle so macOS does not
        // reject a copied Apple system binary as a damaged app.
        let cc = Process()
        cc.executableURL = URL(fileURLWithPath: "/usr/bin/cc")
        cc.arguments = ["-x", "c", "-", "-o", binary]
        let input = Pipe()
        cc.standardInput = input
        try cc.run()
        let source = Data("#include <unistd.h>\nint main(void){sleep(30);return 0;}\n".utf8)
        input.fileHandleForWriting.write(source)
        input.fileHandleForWriting.closeFile()
        cc.waitUntilExit()
        precondition(cc.terminationStatus == 0, "failed to compile fake host test binary")

        let sign = Process()
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["--force", "--sign", "-", path]
        try sign.run()
        sign.waitUntilExit()
        precondition(sign.terminationStatus == 0, "failed to ad-hoc sign fake host app bundle")
    } else {
        try Data("#!/bin/sh\n".utf8).write(to: URL(fileURLWithPath: binary))
        precondition(chmod(binary, 0o755) == 0)
    }
    return URL(fileURLWithPath: path)
}

func testFocusHostIdentity() throws {
    let root = home + "/focus-hosts"
    let app = try makeFakeHostApp(root + "/DoubaoWork.app", bundleID: "test.doubao.work", executable: "DoubaoWork", spawnable: true)
    let mainBinary = app.path + "/Contents/MacOS/DoubaoWork"
    let mainIdentity = appHostIdentity(forExecutablePath: mainBinary)
    check(mainIdentity.host, "test.doubao.work")
    check(mainIdentity.isAppExecutable, true)

    // Electron helpers live in a nested Helper.app under the outer app bundle.
    let helper = root + "/DoubaoWork.app/Contents/Frameworks/DoubaoWork Helper.app/Contents/MacOS/DoubaoWork Helper"
    let helperIdentity = appHostIdentity(forExecutablePath: helper)
    check(helperIdentity.host, "test.doubao.work")
    check(helperIdentity.isAppExecutable, false)

    // A CLI shipped inside another app bundle is only a fallback host, never the terminal.
    let chat = try makeFakeHostApp(root + "/ChatGPT.app", bundleID: "test.chatgpt", executable: "ChatGPT")
    _ = chat
    let cli = appHostIdentity(forExecutablePath: root + "/ChatGPT.app/Contents/Resources/codex")
    check(cli.host, "test.chatgpt")
    check(cli.isAppExecutable, false)
    let shell = appHostIdentity(forExecutablePath: "/bin/zsh")
    check(shell.host, nil)
    check(shell.isAppExecutable, false)

    // Spawn the fake host briefly so terminalInfo exercises real process path discovery.
    let process = Process()
    process.executableURL = URL(fileURLWithPath: mainBinary)
    process.arguments = []
    try process.run()
    defer { process.terminate(); process.waitUntilExit() }
    check(terminalInfo(from: process.processIdentifier).host, "test.doubao.work")
}

func testFocusMatchingAndAutoArchiveAllAgents() {
    check(HostMatch.normalize("Doubao Work.app"), "doubaowork")
    check(HostMatch.normalize("豆包工作"), "豆包工作")
    let aliases = HostMatch.appAliases(bundleID: "com.work.pc.doubao", localizedName: "豆包工作",
                                       bundleName: "DoubaoWork", displayName: nil,
                                       executableName: "DoubaoWork", extra: ["DoubaoWork.app"])
    check(HostMatch.host("com.work.pc.doubao", matches: aliases), true)
    check(HostMatch.host("Doubao Work", matches: aliases), true)
    check(HostMatch.host("豆包工作", matches: aliases), true)
    check(HostMatch.host("unrelated", matches: aliases), false)

    for agent in Agent.allCases {
        // Exact host_app match clears a foreground completion.
        let exact = Store()
        exact.activate([])
        var done = Event(agent: agent, id: "exact", event: .done)
        done.ts = 1; done.host_app = "TestHost"
        exact.apply(done)
        check(exact.counts, [0, 0, 1])
        exact.activate(["testhost"])
        precondition(exact.counts == [0, 0, 0], "\(agent) exact host_app did not clear")

        // Normalized alias/localized-name match: "Doubao Work.app" == "DoubaoWork".
        let normalized = Store()
        normalized.activate([])
        var aliasDone = Event(agent: agent, id: "alias", event: .done)
        aliasDone.ts = 2; aliasDone.host_app = "Test Host.app"
        normalized.apply(aliasDone)
        normalized.activate(["testhost"])
        precondition(normalized.counts == [0, 0, 0], "\(agent) normalized alias did not clear")

        if let name = agent.appNames.first {
            // Localized/canonical application name identifies the agent even when the
            // hook-reported host_app is a helper or otherwise mismatched.
            let named = Store()
            named.activate([])
            var namedDone = Event(agent: agent, id: "named", event: .done)
            namedDone.ts = 3; namedDone.host_app = "HelperProcess"
            named.apply(namedDone)
            named.activate([name])
            precondition(named.counts == [0, 0, 0], "\(agent) localized app name did not clear")

            // Switching to another app must not clear this agent's done card.
            let other = Store()
            other.activate([])
            var keep = Event(agent: agent, id: "keep", event: .done)
            keep.ts = 4; keep.host_app = "HelperProcess"
            other.apply(keep)
            other.activate(["Unrelated Front App"], bundleID: "com.example.unrelated")
            precondition(other.counts == [0, 0, 1], "\(agent) cleared by unrelated app")
        } else {
            // CLI-only agents still clear via terminal aliases from Desktop.aliases().
            let terminal = Store()
            terminal.activate([])
            var cli = Event(agent: agent, id: "cli", event: .done)
            cli.ts = 5; cli.host_app = "Apple_Terminal"
            terminal.apply(cli)
            terminal.activate(["com.apple.terminal", "Terminal", "apple_terminal"])
            precondition(terminal.counts == [0, 0, 0], "\(agent) terminal alias did not clear")
        }

        // Bundle-ID fallback clears when host_app is missing or a helper name.
        if let bundleID = agent.bundleIDs.first {
            let byBundle = Store()
            byBundle.activate([])
            var bundleDone = Event(agent: agent, id: "bundle", event: .done)
            bundleDone.ts = 6; bundleDone.host_app = "UnknownHelper"
            byBundle.apply(bundleDone)
            byBundle.activate(["Localized Name"], bundleID: bundleID.uppercased())
            precondition(byBundle.counts == [0, 0, 0], "\(agent) bundleID fallback did not clear")

            let nilHost = Store()
            nilHost.activate([])
            var noHost = Event(agent: agent, id: "nilhost", event: .done)
            noHost.ts = 7; noHost.host_app = nil
            nilHost.apply(noHost)
            nilHost.activate([], bundleID: bundleID)
            precondition(nilHost.counts == [0, 0, 0], "\(agent) nil host_app did not clear")
        }
    }

    // Done arriving while the host is already front still archives immediately.
    let live = Store()
    live.activate(["豆包工作"], bundleID: "com.work.pc.doubao")
    var doubaoDone = Event(agent: .doubao, id: "front", event: .done)
    doubaoDone.ts = 10; doubaoDone.host_app = "DoubaoWork Helper"
    live.apply(doubaoDone)
    check(live.counts, [0, 0, 0])

    // Errors are not auto-cleared, and background Pi completions keep their explicit policy.
    let errorStore = Store()
    errorStore.activate([])
    var err = Event(agent: .doubao, id: "err", event: .error)
    err.ts = 11; err.host_app = "DoubaoWork"
    errorStore.apply(err)
    errorStore.activate(["DoubaoWork"], bundleID: "com.work.pc.doubao")
    check(errorStore.counts, [0, 1, 0])

    let bg = Store()
    bg.activate([])
    var bgDone = Event(agent: .pi, id: "bg", event: .done)
    bgDone.ts = 12; bgDone.host_app = "com.apple.Terminal"; bgDone.background = true
    bg.apply(bgDone)
    bg.activate(["Terminal"], bundleID: "com.apple.Terminal")
    check(bg.counts, [0, 0, 1])
}

func testFocusHostIsolation() {
    // CLI completion in Terminal stays visible when the same Agent's desktop app fronts.
    for agent in [Agent.codex, .claude, .cursor, .opencode, .antigravity, .dsh] {
        let store = Store()
        store.activate([])
        var e = Event(agent: agent, id: "cli", event: .done)
        e.ts = 1; e.host_app = "com.apple.Terminal"
        store.apply(e)
        check(store.counts, [0, 0, 1])
        let desktopID = agent.bundleIDs.first ?? "com.example.desktop"
        let desktopName = agent.appNames.first ?? "Desktop"
        store.activate([desktopName, desktopID], bundleID: desktopID)
        precondition(store.counts == [0, 0, 1], "\(agent) terminal done cleared by desktop app")

        // The terminal front itself still clears the CLI completion.
        store.activate(["com.apple.terminal", "Terminal", "apple_terminal"])
        precondition(store.counts == [0, 0, 0], "\(agent) terminal front did not clear")

        // Completion arriving while the desktop app is already front stays visible.
        let live = Store()
        live.activate([desktopName, desktopID], bundleID: desktopID)
        var late = Event(agent: agent, id: "while-desktop", event: .done)
        late.ts = 2; late.host_app = "com.apple.Terminal"
        live.apply(late)
        precondition(live.counts == [0, 0, 1], "\(agent) terminal done suppressed while desktop front")
    }

    // A CLI running in another Agent's terminal app (e.g. Codex inside Cursor) is not
    // cleared by ChatGPT/Codex desktop opening.
    let codex = Store()
    codex.activate([])
    var codexInCursor = Event(agent: .codex, id: "cursor-cli", event: .done)
    codexInCursor.ts = 3; codexInCursor.host_app = "com.todesktop.230313mzl4w4u92"
    codex.apply(codexInCursor)
    codex.activate(["ChatGPT", "Codex", "com.openai.codex"], bundleID: "com.openai.codex")
    check(codex.counts, [0, 0, 1])
    codex.activate(["Cursor", "com.todesktop.230313mzl4w4u92"], bundleID: "com.todesktop.230313mzl4w4u92")
    check(codex.counts, [0, 0, 0])

    // Unknown/helper/empty host_app still allows the Agent-level fallback for external
    // hosts whose actual Bundle ID differs from the community-observed value.
    let doubao = Store()
    doubao.activate([])
    var helper = Event(agent: .doubao, id: "helper", event: .done)
    helper.ts = 4; helper.host_app = "DoubaoWork Helper"
    doubao.apply(helper)
    doubao.activate(["豆包工作"], bundleID: "com.vendor.unknown")
    check(doubao.counts, [0, 0, 0])
}

func testFocusDestinationAllAgents() {
    for agent in Agent.allCases {
        var session = Session(id: agent.rawValue + ":a", agent: agent, status: .done, since: Date(), updated: Date())
        let terminal = FakeRunningApp(id: "com.apple.Terminal", aliases: ["terminal", "com.apple.terminal"])
        let target = FakeRunningApp(id: "com.example.target", aliases: [agent.appNames.first ?? "target"])

        // Exact alias and normalized case/space/.app matching.
        session.host = "Test Host.app"
        let exact = FakeRunningApp(id: "com.example.exact", aliases: ["testhost"])
        check(session.destination(in: [exact], aliases: { $0.aliases }, bundleID: { $0.id })?.id, "com.example.exact")

        session.host = (agent.appNames.first ?? "target").uppercased() + ".app"
        check(session.destination(in: [target], aliases: { $0.aliases }, bundleID: { $0.id })?.id, "com.example.target")

        // Bundle-ID fallback when host_app mismatches or is absent.
        if let bundleID = agent.bundleIDs.first {
            let desktop = FakeRunningApp(id: bundleID, aliases: ["unrelated-localized-name"])
            session.host = "HelperProcess"
            check(session.destination(in: [terminal, desktop], aliases: { $0.aliases },
                                     bundleID: { $0.id })?.id, bundleID)
            session.host = nil
            check(session.destination(in: [desktop], aliases: { $0.aliases },
                                     bundleID: { $0.id })?.id, bundleID)
        }

        // Changed/unknown bundle ID: identify by the app's localized/canonical name.
        if let name = agent.appNames.first {
            let localized = FakeRunningApp(id: "com.example.changed", aliases: [name.lowercased()])
            session.host = "HelperProcess"
            check(session.destination(in: [localized], aliases: { $0.aliases },
                                     bundleID: { $0.id })?.id, "com.example.changed")
        }

        // A CLI session in Terminal still prefers Terminal over an installed desktop app.
        if let bundleID = agent.bundleIDs.first {
            let desktop = FakeRunningApp(id: bundleID, aliases: ["wrong"])
            session.host = "Terminal"
            check(session.destination(in: [desktop, terminal], aliases: { $0.aliases },
                                     bundleID: { $0.id })?.id, "com.apple.Terminal")
        }
    }

    // Explicit Doubao Work / WorkBuddy regressions for localized and unknown bundle IDs.
    var doubao = Session(id: "doubao:1", agent: .doubao, status: .done, since: Date(), updated: Date())
    doubao.host = "Doubao Work.app"
    let doubaoApp = FakeRunningApp(id: "com.vendor.doubaowork", aliases: ["豆包工作", "doubao work"])
    check(doubao.destination(in: [doubaoApp], aliases: { $0.aliases }, bundleID: { $0.id })?.id, "com.vendor.doubaowork")

    var workbuddy = Session(id: "workbuddy:1", agent: .workbuddy, status: .done, since: Date(), updated: Date())
    workbuddy.host = nil
    let wbApp = FakeRunningApp(id: "com.vendor.workbuddy.new", aliases: ["WorkBuddy"])
    check(workbuddy.destination(in: [wbApp], aliases: { $0.aliases }, bundleID: { $0.id })?.id, "com.vendor.workbuddy.new")
}

func testFocusActivationAndArchiveFlow() {
    // State machine: target active -> archive; unchanged front -> fallback allowed;
    // user switched to a third app -> never steal focus; transient island front is allowed.
    check(FocusActivation.followUp(targetActive: true, targetTerminated: false, hasBundleURL: true,
                                   targetPID: 30, clickedFrontPID: 10, currentFrontPID: 10), .archive)
    check(FocusActivation.followUp(targetActive: false, targetTerminated: false, hasBundleURL: true,
                                   targetPID: 30, clickedFrontPID: 10, currentFrontPID: 10), .openApplication)
    check(FocusActivation.followUp(targetActive: false, targetTerminated: false, hasBundleURL: true,
                                   targetPID: 30, clickedFrontPID: 10, currentFrontPID: 20), .stop)
    check(FocusActivation.followUp(targetActive: false, targetTerminated: false, hasBundleURL: true,
                                   targetPID: 30, clickedFrontPID: 10, currentFrontPID: 30), .archive)
    check(FocusActivation.followUp(targetActive: false, targetTerminated: false, hasBundleURL: true,
                                   targetPID: 30, clickedFrontPID: 10, currentFrontPID: 99, islandPID: 99), .openApplication)
    check(FocusActivation.followUp(targetActive: false, targetTerminated: true, hasBundleURL: true,
                                   targetPID: 30, clickedFrontPID: 10, currentFrontPID: 10), .stop)
    check(FocusActivation.followUp(targetActive: false, targetTerminated: false, hasBundleURL: false,
                                   targetPID: 30, clickedFrontPID: 10, currentFrontPID: 10), .stop)
    check(FocusActivation.followUp(targetActive: false, targetTerminated: false, hasBundleURL: true,
                                   targetPID: 30, clickedFrontPID: nil, currentFrontPID: 20), .stop)
    check(FocusActivation.isActive(true, frontmostBundleID: nil, targetBundleID: nil), true)
    check(FocusActivation.isActive(false, frontmostBundleID: "com.example.app", targetBundleID: "COM.EXAMPLE.APP"), true)
    check(FocusActivation.isActive(false, frontmostBundleID: "com.example.other", targetBundleID: "com.example.app"), false)
    check(FocusActivation.isActive(false, frontmostBundleID: nil, targetBundleID: "com.example.app"), false)

    // Click fallback when the app becomes active without an activation notification.
    for agent in [Agent.doubao, .workbuddy] {
        let store = Store()
        store.activate([])
        var e = Event(agent: agent, id: "click", event: .done)
        e.ts = 1; e.host_app = "HelperProcess"; e.workspace = "/tmp/click"
        store.apply(e)
        let card = store.ordered[0]
        let app = FakeRunningApp(id: "com.example.localized", aliases: [agent.appNames.first ?? "app"])
        var copy = card; copy.host = "HelperProcess"
        let found = copy.destination(in: [app], aliases: { $0.aliases }, bundleID: { $0.id })
        check(found?.id, "com.example.localized")
        // Activation notification path.
        store.activate(app.aliases, bundleID: "com.unknown.changed")
        check(store.counts, [0, 0, 0])

        // Explicit archiveOpened path (no notification) for a fresh card.
        store.activate([])
        var second = Event(agent: agent, id: "click2", event: .working)
        second.ts = 2; second.host_app = "HelperProcess"; second.workspace = "/tmp/click"
        store.apply(second)
        second.event = .done; second.ts = 3
        store.apply(second)
        let again = store.ordered[0]
        store.archiveOpened(again)
        check(store.counts, [0, 0, 0])
    }
}
