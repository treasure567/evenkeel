import Foundation

struct SocketError: Error, CustomStringConvertible {
    let step: String
    let code: Int32

    init(_ step: String) {
        self.step = step
        code = errno
    }

    var description: String { "\(step) failed: \(String(cString: strerror(code)))" }
}

final class SocketServer {
    private let path: String
    private let allowedUID: uid_t
    private let handler: (Data) -> Data
    private let listener: Int32

    init(path: String, allowedUID: uid_t, handler: @escaping (Data) -> Data) throws {
        self.path = path
        self.allowedUID = allowedUID
        self.handler = handler

        guard var address = UnixSocket.address(path) else { throw SocketError("socket path") }
        unlink(path)
        listener = socket(AF_UNIX, SOCK_STREAM, 0)
        guard listener >= 0 else { throw SocketError("socket") }
        let bound = UnixSocket.withSockaddr(&address) { bind(listener, $0, $1) }
        guard bound == 0 else { throw SocketError("bind") }
        // Anyone may connect; each connection is checked against the installing user's uid below.
        chmod(path, 0o666)
        guard listen(listener, 16) == 0 else { throw SocketError("listen") }

        let thread = Thread { [weak self] in self?.acceptLoop() }
        thread.name = "evenkeel-socket"
        thread.start()
    }

    func stop() {
        close(listener)
        unlink(path)
    }

    private func acceptLoop() {
        while true {
            let client = accept(listener, nil, nil)
            if client < 0 {
                if errno == EBADF || errno == EINVAL { return }
                continue
            }
            serve(client)
            close(client)
        }
    }

    private func serve(_ client: Int32) {
        UnixSocket.setTimeouts(client, seconds: 3)
        var uid: uid_t = 0
        var gid: gid_t = 0
        guard getpeereid(client, &uid, &gid) == 0, uid == 0 || uid == allowedUID else {
            Log.error("rejected connection from uid \(uid)")
            return
        }
        let request = UnixSocket.readUntilNewlineOrEOF(client)
        guard !request.isEmpty else { return }
        var response = DispatchQueue.main.sync { handler(request) }
        response.append(0x0A)
        _ = UnixSocket.writeAll(client, response)
    }
}
