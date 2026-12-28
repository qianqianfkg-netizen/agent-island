import Foundation
import Shared

func check<T: Equatable>(_ a: T, _ b: T, line: Int = #line) {
    precondition(a == b, "line \(line): \(a) != \(b)")
}

func requireTempHome(line: Int = #line) {
    let raw = ProcessInfo.processInfo.environment["TMPDIR"] ?? "/tmp"
    let base = URL(fileURLWithPath: raw).standardizedFileURL.path
    let resolved = URL(fileURLWithPath: home).standardizedFileURL.path
    precondition(resolved.hasPrefix(base + "/island-check.") || resolved.hasPrefix("/tmp/island-check."), "line \(line): not a temporary HOME")
}

func writeFile(_ file: URL, _ data: Data) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: file)
}

func launchFakeCodex(root: String) throws -> Process {
    let fm = FileManager.default
    let dir = root + "/bin"
    try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let path = dir + "/codex"
    if !fm.fileExists(atPath: path) {
        try fm.copyItem(atPath: "/bin/sleep", toPath: path)
        chmod(path, 0o755)
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = ["60"]
    process.currentDirectoryURL = URL(fileURLWithPath: root)
    try process.run()
    return process
}

func makeFakeIslandApp(_ path: String, helper: String = "#!/bin/sh\n# v1\n") throws -> URL {
    let fm = FileManager.default
    try fm.createDirectory(atPath: path + "/Contents/Helpers", withIntermediateDirectories: true)
    let plist = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict><key>CFBundleIdentifier</key><string>local.agent-island</string></dict></plist>
    """
    try Data(plist.utf8).write(to: URL(fileURLWithPath: path + "/Contents/Info.plist"))
    let helperPath = path + Probe.helperSuffix
    try Data(helper.utf8).write(to: URL(fileURLWithPath: helperPath))
    precondition(chmod(helperPath, 0o755) == 0)
    return URL(fileURLWithPath: path)
}
