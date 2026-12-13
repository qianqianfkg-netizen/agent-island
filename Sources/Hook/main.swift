import Foundation
import Shared

// Connect before reading stdin: an absent island costs no parsing or process inspection.
signal(SIGPIPE, SIG_IGN)
let fd = socket(AF_UNIX, SOCK_STREAM, 0)
guard fd >= 0, var address = unixAddress(socketPath), fcntl(fd, F_SETFL, O_NONBLOCK) == 0,
      withSockaddr(&address, { connect(fd, $0, $1) }) == 0 else { exit(0) }
if let event = try? JSONDecoder().decode(Event.self, from: FileHandle.standardInput.readDataToEndOfFile()),
   var data = try? JSONEncoder().encode(event) {
    data.append(10)
    writeAll(fd, data)
}
