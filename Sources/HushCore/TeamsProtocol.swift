import Foundation

/// Messages of the Teams local "third-party app" WebSocket API.
public enum TeamsProtocol {
    public struct MeetingState: Decodable, Equatable, Sendable {
        public var isMuted: Bool?
        public var isInMeeting: Bool?

        public init(isMuted: Bool?, isInMeeting: Bool?) {
            self.isMuted = isMuted
            self.isInMeeting = isInMeeting
        }
    }

    public struct MeetingUpdate: Decodable, Equatable, Sendable {
        public var meetingState: MeetingState?
    }

    /// Every field is optional: Teams sends partial messages, and unknown fields must not break us.
    public struct ServerMessage: Decodable, Equatable, Sendable {
        public var tokenRefresh: String?
        public var meetingUpdate: MeetingUpdate?
        public var errorMsg: String?
    }

    private struct Command: Encodable {
        var action: String
        var parameters: [String: String] = [:]
        var requestId: Int
    }

    public static func decode(_ text: String) -> ServerMessage? {
        try? JSONDecoder().decode(ServerMessage.self, from: Data(text.utf8))
    }

    /// Uses the explicit `mute`/`unmute` actions, never `toggle-mute`, so a repeat is harmless.
    public static func command(muted: Bool, requestID: Int) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(Command(action: muted ? "mute" : "unmute", requestId: requestID))
        return String(decoding: data, as: UTF8.self)
    }

    public static func url(port: Int = 8124, token: String?, appVersion: String) -> URL {
        var parts = URLComponents()
        parts.scheme = "ws"
        parts.host = "127.0.0.1"
        parts.port = port
        parts.path = "/"
        parts.queryItems = [
            URLQueryItem(name: "protocol-version", value: "2.0.0"),
            URLQueryItem(name: "manufacturer", value: "Hush"),
            URLQueryItem(name: "device", value: "Mac"),
            URLQueryItem(name: "app", value: "Hush"),
            URLQueryItem(name: "app-version", value: appVersion),
        ]
        if let token { parts.queryItems?.append(URLQueryItem(name: "token", value: token)) }
        return parts.url!
    }
}
