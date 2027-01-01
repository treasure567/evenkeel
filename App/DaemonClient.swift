import Foundation

enum ClientError: LocalizedError {
    case notRunning
    case badResponse
    case rejected(String)

    var errorDescription: String? {
        switch self {
        case .notRunning: return "The Even Keel helper is not running."
        case .badResponse: return "The Even Keel helper sent an unreadable reply."
        case .rejected(let message): return message
        }
    }
}

enum DaemonClient {
    static func send(_ request: Request) throws -> Response {
        guard var address = UnixSocket.address(HelperInfo.socketPath) else { throw ClientError.notRunning }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ClientError.notRunning }
        defer { close(fd) }
        UnixSocket.setTimeouts(fd, seconds: 4)

        let connected = UnixSocket.withSockaddr(&address) { connect(fd, $0, $1) }
        guard connected == 0 else { throw ClientError.notRunning }

        var payload = try JSONEncoder().encode(request)
        payload.append(0x0A)
        guard UnixSocket.writeAll(fd, payload) else { throw ClientError.notRunning }

        let reply = UnixSocket.readUntilNewlineOrEOF(fd)
        guard let response = try? JSONDecoder().decode(Response.self, from: reply) else { throw ClientError.badResponse }
        return response
    }

    static func status() throws -> DaemonStatus {
        try perform(Request(.status))
    }

    @discardableResult
    static func perform(_ request: Request) throws -> DaemonStatus {
        let response = try send(request)
        guard response.ok, let status = response.status else {
            throw ClientError.rejected(response.error ?? "The helper refused the request.")
        }
        return status
    }

    static func updateSettings(_ change: (inout Settings) -> Void) throws -> DaemonStatus {
        var settings = try status().settings
        change(&settings)
        return try perform(Request(.updateSettings, settings: settings))
    }
}
