import Foundation
import Shared

final class Server {
    private let path: String
    private var inode: ino_t = 0
    private var listener: DispatchSourceRead?
    private var clients: [Int32: DispatchSourceRead] = [:]
    private let receive: (Event) -> Void
    private let decoder = JSONDecoder()

    init(path: String = socketPath, receive: @escaping (Event) -> Void) throws {
        self.receive = receive
        self.path = path
        guard var addr = unixAddress(path) else { throw POSIXError(.ENAMETOOLONG) }
        let dir = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let lock = open(path + ".lock", O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw POSIXError(.EACCES) }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        do {
            guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw POSIXError(.EADDRINUSE) }
            var info = stat()
            if lstat(path, &info) == 0 {
                guard info.st_mode & S_IFMT == S_IFSOCK, info.st_uid == getuid() else { throw POSIXError(.EEXIST) }
                let probe = socket(AF_UNIX, SOCK_STREAM, 0)
                defer { close(probe) }
                _ = fcntl(probe, F_SETFL, O_NONBLOCK)
                guard withSockaddr(&addr, { connect(probe, $0, $1) }) < 0, errno == ECONNREFUSED else { throw POSIXError(.EADDRINUSE) }
                unlink(path)
            }
            guard fd >= 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0,
                  withSockaddr(&addr, { bind(fd, $0, $1) }) == 0,
                  chmod(path, 0o600) == 0, listen(fd, 64) == 0 else { throw POSIXError(.EACCES) }
        } catch {
            close(lock); close(fd); throw error
        }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        var info = stat()
        if lstat(path, &info) == 0 { inode = info.st_ino }
        source.setCancelHandler { close(fd); close(lock) }
        source.setEventHandler { [weak self] in
            guard let self else { return }
            for _ in 0..<32 {
                let client = accept(fd, nil, nil)
                if client < 0 { break }
                guard clients.count < 128, fcntl(client, F_SETFL, O_NONBLOCK) == 0 else { close(client); continue }
                readLines(client)
            }
        }
        listener = source
        source.resume()
    }

    private func readLines(_ fd: Int32) {
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        var bytes = Data()
        let expiry = DispatchWorkItem { [weak self] in self?.clients.removeValue(forKey: fd)?.cancel() }
        source.setCancelHandler { expiry.cancel(); close(fd) }
        source.setEventHandler { [weak self] in
            guard let self else { return }
            var buf = [UInt8](repeating: 0, count: 8192)
            let n = read(fd, &buf, buf.count)
            if n < 0 && (errno == EAGAIN || errno == EINTR) { return }
            guard n > 0 else { clients.removeValue(forKey: fd)?.cancel(); return }
            bytes.append(contentsOf: buf.prefix(n))
            while let newline = bytes.firstIndex(of: 10) {
                let line = bytes[..<newline]
                if line.count <= 16384, let event = try? decoder.decode(Event.self, from: line) { receive(event) }
                bytes.removeSubrange(...newline)
            }
            if bytes.count > 16384 { clients.removeValue(forKey: fd)?.cancel() }
        }
        clients[fd] = source
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: expiry)
        source.resume()
    }

    func stop() {
        guard listener != nil else { return }
        var info = stat()
        if lstat(path, &info) == 0, info.st_ino == inode, info.st_mode & S_IFMT == S_IFSOCK { unlink(path) }
        listener?.cancel(); listener = nil
        clients.values.forEach { $0.cancel() }
    }

    deinit { stop() }
}
