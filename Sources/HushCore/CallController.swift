/// An app's own mute API, such as the Teams local WebSocket.
public protocol RemoteControl: Sendable {
    func isConnected() async -> Bool
    /// nil when not connected.
    func snapshot() async -> CallSnapshot?
    /// true once the app reports the requested state.
    func setMuted(_ muted: Bool) async -> Bool
}

public enum ButtonReading: Equatable, Sendable {
    case found(MuteState)
    case notFound
    case denied
}

/// The app's on-screen mute button. Implementations must not bring the app to the front.
public protocol CallUI: Sendable {
    /// Checks by asking the app something, not just by looking for its process.
    func connection() async -> AppConnection
    /// `searchNow` looks again even if a recent search found nothing.
    func readButton(searchNow: Bool) async -> ButtonReading
    func pressButton() async -> Bool
}

public struct AudioUse: Equatable, Sendable {
    public var recording: Bool
    public var playing: Bool

    public init(recording: Bool, playing: Bool) {
        self.recording = recording
        self.playing = playing
    }
}

public protocol AudioActivity: Sendable {
    func use(by app: CallApp) -> AudioUse
}

/// Mutes one call app by the most reliable route available:
/// its API, then its mute button.
///
/// There is deliberately no keyboard shortcut route. Slack's global ⌘⇧Space brings its window to the
/// front, and the Teams shortcut only works when Teams is already in front.
public actor CallController: CallControlling {
    public nonisolated let app: CallApp
    private let remote: (any RemoteControl)?
    private let ui: any CallUI
    private let activity: any AudioActivity
    private let confirmationAttempts: Int
    private let confirmationInterval: Duration

    public init(
        app: CallApp, remote: (any RemoteControl)? = nil, ui: any CallUI, activity: any AudioActivity,
        confirmationAttempts: Int = 20, confirmationInterval: Duration = .milliseconds(50)
    ) {
        self.app = app
        self.remote = remote
        self.ui = ui
        self.activity = activity
        self.confirmationAttempts = confirmationAttempts
        self.confirmationInterval = confirmationInterval
    }

    public func connection() async -> AppConnection {
        let direct = await ui.connection()
        guard direct != .notInstalled, direct != .notOpen else { return direct }
        return await remote?.isConnected() == true ? .connectedByAPI : direct
    }

    public func snapshot() async -> CallSnapshot {
        if let state = await remote?.snapshot(), state.inCall { return state }
        let use = activity.use(by: app)
        // Searching a window's elements is slow, so only do it while the app is using audio.
        guard use.recording || use.playing else { return .idle }
        if case .found(let state) = await ui.readButton(searchNow: false) {
            return CallSnapshot(inCall: true, mute: state)
        }
        return CallSnapshot(inCall: use.recording, mute: .unknown)
    }

    public func setMuted(_ muted: Bool) async -> MuteOutcome {
        if let state = await remote?.snapshot(), state.inCall, await remote?.setMuted(muted) == true {
            return .confirmed
        }

        let target: MuteState = muted ? .muted : .live
        switch await ui.readButton(searchNow: true) {
        case .found(target): return .confirmed
        case .denied: return .needsPermission
        case .notFound: return .failed
        case .found: break
        }
        guard await ui.pressButton() else { return .failed }
        for _ in 0..<confirmationAttempts {
            if await ui.readButton(searchNow: false) == .found(target) { return .confirmed }
            try? await Task.sleep(for: confirmationInterval)
        }
        return .unconfirmed
    }
}
