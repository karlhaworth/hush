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
    func snapshot() async -> CallSnapshot
    /// `allowBlindToggle` permits a toggle when the app's current state can't be read.
    func setMuted(_ muted: Bool, allowBlindToggle: Bool) async -> MuteOutcome
}
