/// A call app that Hush knows how to mute.
public enum CallApp: String, CaseIterable, Sendable {
    case teams
    case slack

    public var displayName: String {
        switch self {
        case .teams: "Microsoft Teams"
        case .slack: "Slack"
        }
    }

    public var bundleID: String {
        switch self {
        case .teams: "com.microsoft.teams2"
        case .slack: "com.tinyspeck.slackmacgap"
        }
    }

    /// Both apps run calls in helper processes such as `com.tinyspeck.slackmacgap.helper`.
    public func owns(bundleID candidate: String) -> Bool {
        candidate == bundleID || candidate.hasPrefix(bundleID + ".")
    }
}

public enum MuteState: Equatable, Sendable {
    case muted, live, unknown
}

public struct CallSnapshot: Equatable, Sendable {
    public var inCall: Bool
    public var mute: MuteState

    public init(inCall: Bool, mute: MuteState) {
        self.inCall = inCall
        self.mute = mute
    }

    public static let idle = CallSnapshot(inCall: false, mute: .unknown)
}

/// Whether Hush can reach a call app right now.
public enum AppConnection: Equatable, Sendable {
    case notInstalled, notOpen, needsPermission
    /// Open and permitted, but not answering. Normal for a moment while an app starts.
    case notResponding
    /// The app answered an Accessibility request.
    case connected
    /// The app's own API is connected.
    case connectedByAPI

    public var isConnected: Bool { self == .connected || self == .connectedByAPI }
}

public enum MuteOutcome: Equatable, Sendable {
    /// The app itself reports the requested state.
    case confirmed
    /// A command went out, but the app did not report the result.
    case unconfirmed
    case needsPermission
    case failed
}

public protocol CallControlling: Sendable {
    var app: CallApp { get }
    func connection() async -> AppConnection
    func snapshot() async -> CallSnapshot
    func setMuted(_ muted: Bool) async -> MuteOutcome
}
