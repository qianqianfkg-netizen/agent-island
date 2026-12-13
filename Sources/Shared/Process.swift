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

// Walk up from `pid`: the first non-shell process is the agent, the first app executable is the terminal.
package func terminalInfo(from pid: pid_t) -> (host: String?, pid: Int32?) {
    var host: String?
    let shells: Set = ["sh", "bash", "zsh", "dash", "fish"]
    var agent: Int32?
    var pid = pid
    for _ in 0..<12 where pid > 1 {
        guard let path = executablePath(pid) else { break }
        if agent == nil && !shells.contains((path as NSString).lastPathComponent) { agent = pid }
        // Only an app's own executable (Contents/MacOS) counts: a CLI shipped inside an app's Resources,
        // like Codex inside ChatGPT.app, is the agent, not the terminal.
        if path.contains(".app/Contents/MacOS/"), let range = path.range(of: ".app/") {
            host = String(path[..<range.lowerBound].split(separator: "/").last ?? "")
            break
        }
        guard let next = parentPID(pid) else { break }
        pid = next
    }
    return (host, agent)
}
