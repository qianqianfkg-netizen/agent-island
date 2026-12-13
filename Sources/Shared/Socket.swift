import Foundation

// Shared by the app and the hook: where the app listens.
// $HOME like any Unix tool (NSHomeDirectory() ignores it); the demo and tests point it at a scratch folder.
package let home = getenv("HOME").map { String(cString: $0) } ?? NSHomeDirectory()
package let islandDir = home + "/.notch-island"
package let socketPath = getenv("NOTCH_ISLAND_SOCKET").map { String(cString: $0) } ?? islandDir + "/run/island.sock"

package func unixAddress(_ path: String) -> sockaddr_un? {
    var addr = sockaddr_un()
    guard path.hasPrefix("/"), path.utf8.count < MemoryLayout.size(ofValue: addr.sun_path) else { return nil }
    addr.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &addr.sun_path) { buf in
        buf.copyBytes(from: Array(path.utf8.prefix(buf.count - 1)))
    }
    return addr
}

package func withSockaddr<T>(_ addr: inout sockaddr_un, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
    withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
}

// A signal or a short poll timeout must not restart the caller's time budget.
package func waitForFD(_ fd: Int32, _ events: Int32, until deadline: DispatchTime) -> Bool {
    var item = pollfd(fd: fd, events: Int16(events), revents: 0)
    while true {
        let now = DispatchTime.now().uptimeNanoseconds
        guard now < deadline.uptimeNanoseconds else { return false }
        let ms = (deadline.uptimeNanoseconds - now + 999_999) / 1_000_000
        let result = poll(&item, 1, Int32(ms))
        if result > 0 { return Int32(item.revents) & (events | POLLHUP) != 0 }
        if result < 0 && errno != EINTR { return false }
    }
}

package func writeAll(_ fd: Int32, _ data: Data) {
    let deadline = DispatchTime.now() + .milliseconds(50)
    data.withUnsafeBytes { raw in
        var offset = 0
        while offset < raw.count, DispatchTime.now() < deadline {
            let n = write(fd, raw.baseAddress! + offset, raw.count - offset)
            if n > 0 { offset += n; continue }
            if n < 0 && errno == EINTR { continue }
            guard n < 0, errno == EAGAIN || errno == EWOULDBLOCK,
                  waitForFD(fd, POLLOUT, until: deadline) else { return }
        }
    }
}
