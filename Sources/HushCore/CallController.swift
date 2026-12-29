/// An app's own mute API, such as the Teams local WebSocket.
public protocol RemoteControl: Sendable {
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

/// The app's on-screen mute button.
public protocol CallUI: Sendable {
    func readButton() async -> ButtonReading
    func pressButton() async -> Bool
    /// Sends the app's own global mute shortcut. false if there is none or it can't be sent.
    func sendShortcut() async -> Bool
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
/// its API, then its mute button, then its keyboard shortcut.
public actor CallController: CallControlling {
    public nonisolated let app: CallApp
    private let remote: (any RemoteControl)?
    private let ui: any CallUI
    private let activity: any AudioActivity
    private let confirmationAttempts: Int
    private let confirmationInterval: Duration
    /// True after muting by a shortcut whose result could not be read.
    private var blindlyMuted = false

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

    public func snapshot() async -> CallSnapshot {
        if let state = await remote?.snapshot(), state.inCall { return state }
        let use = activity.use(by: app)
        // Searching a window's elements is slow, so only do it while the app is using audio.
        guard use.recording || use.playing else {
            blindlyMuted = false
            return .idle
        }
        if case .found(let state) = await ui.readButton() {
            blindlyMuted = false
            return CallSnapshot(inCall: true, mute: state)
        }
        // An app may stop recording once muted, so a call we muted blindly still counts.
        return CallSnapshot(inCall: use.recording || blindlyMuted, mute: .unknown)
    }

    public func setMuted(_ muted: Bool, allowBlindToggle: Bool) async -> MuteOutcome {
        if let state = await remote?.snapshot(), state.inCall, await remote?.setMuted(muted) == true {
            return .confirmed
        }

        let target: MuteState = muted ? .muted : .live
        let reading = await ui.readButton()
        if case .found(let state) = reading {
            if state == target { return .confirmed }
            guard await ui.pressButton() else { return .failed }
            for _ in 0..<confirmationAttempts {
                if await ui.readButton() == .found(target) { return .confirmed }
                try? await Task.sleep(for: confirmationInterval)
            }
            return .unconfirmed
        }

        // The shortcut is a toggle. When unmuting, only undo a toggle that Hush sent.
        if allowBlindToggle, muted != blindlyMuted, await ui.sendShortcut() {
            blindlyMuted = muted
            return .unconfirmed
        }
        return reading == .denied ? .needsPermission : .failed
    }
}
