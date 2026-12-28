import Foundation

// Process helpers shared by the hook (walks up from itself) and the app (walks up from a Claude process).

func processInfo(_ pid: pid_t) -> kinfo_proc? {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
    return info
}

func parentPID(_ pid: pid_t) -> pid_t? {
    processInfo(pid)?.kp_eproc.e_ppid
}

// Seconds since 1970, used to tell a live Claude process from a reused PID.
package func processStart(_ pid: pid_t) -> Double? {
    guard let tv = processInfo(pid)?.kp_proc.p_un.__p_starttime else { return nil }
    return Double(tv.tv_sec) + Double(tv.tv_usec) / 1_000_000
}

func executablePath(_ pid: pid_t) -> String? {
    var buf = [CChar](repeating: 0, count: 4096)
    return proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : nil
}

// Find a live host process whose cwd matches a rollout's recorded workdir. Used by recovery so
// a stale transcript cannot resurrect a card after its CLI exited. A cwd match alone is not
// enough: unrelated processes (sleep, shells, editors) often share the directory, so callers
// must also name the trusted executable(s). Bounded and best-effort: macOS only exposes another
// process's cwd when the user has sufficient privileges.
package func runningPID(in workdir: String, executableNames: Set<String>, startedBefore deadline: Date? = nil) -> Int32? {
    let wanted = (workdir as NSString).resolvingSymlinksInPath
    let count = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
    guard count > 0 else { return nil }
    var pids = [pid_t](repeating: 0, count: Int(count) + 16)
    let filled = pids.withUnsafeMutableBytes { raw in
        proc_listpids(UInt32(PROC_ALL_PIDS), 0, raw.baseAddress, Int32(raw.count))
    }
    guard filled > 0 else { return nil }
    for pid in pids.prefix(Int(filled) / MemoryLayout<pid_t>.size) where pid > 1 {
        guard processInfo(pid) != nil, let path = executablePath(pid),
              executableNames.contains((path as NSString).lastPathComponent) else { continue }
        if let deadline {
            guard let started = processStart(pid), started <= deadline.timeIntervalSince1970 + 0.05 else { continue }
        }
        var info = proc_vnodepathinfo()
        let size = withUnsafeMutablePointer(to: &info) { pointer in
            proc_pidinfo(pid, Int32(PROC_PIDVNODEPATHINFO), 0, pointer, Int32(MemoryLayout<proc_vnodepathinfo>.size))
        }
        guard size == MemoryLayout<proc_vnodepathinfo>.size, info.pvi_cdir.vip_path.0 != 0 else { continue }
        let cwd = withUnsafePointer(to: &info.pvi_cdir.vip_path) { pointer in
            String(cString: UnsafeRawPointer(pointer).assumingMemoryBound(to: CChar.self))
        }
        guard (cwd as NSString).resolvingSymlinksInPath == wanted else { continue }
        return pid
    }
    return nil
}

// Resolve the enclosing app bundle for an executable path. A top-level app executable
// (`Foo.app/Contents/MacOS/Foo`) identifies the host immediately; nested helpers and
// bundled CLIs only provide a fallback so a CLI launched from a terminal still reports
// the terminal instead of the app that happens to ship the binary.
package func appHostIdentity(forExecutablePath path: String) -> (host: String?, isAppExecutable: Bool) {
    func host(forPrefix prefix: String) -> String? {
        let app = prefix + ".app"
        let name = String(prefix.split(separator: "/").last ?? "")
        if let id = Bundle(path: app)?.bundleIdentifier, !id.isEmpty { return id }
        return name.isEmpty ? nil : name
    }
    if path.components(separatedBy: ".app/").count == 2,
       let range = path.range(of: ".app/Contents/MacOS/") {
        return (host(forPrefix: String(path[..<range.lowerBound])), true)
    }
    if let range = path.range(of: ".app/") {
        return (host(forPrefix: String(path[..<range.lowerBound])), false)
    }
    return (nil, false)
}

// Walk up from `pid`: the first non-shell process is the agent, the first app executable is the terminal.
package func terminalInfo(from pid: pid_t) -> (host: String?, pid: Int32?) {
    var host: String?
    var fallbackHost: String?
    let shells: Set = ["sh", "bash", "zsh", "dash", "fish"]
    var agent: Int32?
    var pid = pid
    for _ in 0..<12 where pid > 1 {
        guard let path = executablePath(pid) else { break }
        if agent == nil && !shells.contains((path as NSString).lastPathComponent) { agent = pid }
        let identity = appHostIdentity(forExecutablePath: path)
        // Only an app's own executable (Contents/MacOS) counts: a CLI or helper shipped inside
        // another app bundle, like Codex inside ChatGPT.app, is the agent, not the terminal.
        // Count nested `.app/` components so bundled CLIs keep walking up to Terminal/ChatGPT.
        if identity.isAppExecutable {
            host = identity.host
            break
        }
        if fallbackHost == nil, let candidate = identity.host { fallbackHost = candidate }
        guard let next = parentPID(pid) else { break }
        pid = next
    }
    return (host ?? fallbackHost, agent)
}
