/// Wording for the menu.
public enum StatusText {
    public static func app(_ connection: AppConnection?, call: CallSnapshot?, outcome: MuteOutcome?) -> String {
        if call?.inCall == true { return Self.call(call, outcome: outcome) }
        switch connection {
        case nil: return "checking…"
        case .notInstalled: return "not installed"
        case .notOpen: return "not open"
        case .needsPermission: return "open, needs permission"
        case .notResponding: return "open, not responding"
        case .connected: return "connected, no call"
        case .connectedByAPI: return "connected through its API, no call"
        }
    }

    static func call(_ call: CallSnapshot?, outcome: MuteOutcome?) -> String {
        guard let call, call.inCall else { return "no call" }
        switch (call.mute, outcome) {
        case (.muted, _): return "muted"
        case (.live, .failed): return "not muted, couldn't press mute"
        case (.live, _): return "not muted"
        case (.unknown, .needsPermission): return "in a call, needs permission"
        case (.unknown, .failed): return "in a call, mute button not found"
        case (.unknown, _): return "in a call, mute state unknown"
        }
    }

    public static func micProblem(_ name: String, muted: Bool) -> String {
        muted ? "⚠ Hush can't mute “\(name)”" : "⚠ “\(name)” is still muted"
    }
}
