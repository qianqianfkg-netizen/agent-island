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

package func writeAll(_ fd: Int32, _ data: Data) {
    data.withUnsafeBytes { raw in
        var offset = 0
        while offset < raw.count {
            let n = write(fd, raw.baseAddress! + offset, raw.count - offset)
            if n <= 0 { return }
            offset += n
        }
    }
}
