/// Wording for the menu.
public enum StatusText {
    public static func call(_ call: CallSnapshot?, outcome: MuteOutcome?) -> String {
        guard let call, call.inCall else { return "no call" }
        switch (call.mute, outcome) {
        case (.muted, _): return "muted"
        case (.live, .failed): return "not muted, couldn't press mute"
        case (.live, _): return "not muted"
        case (.unknown, .unconfirmed): return "shortcut sent, not confirmed"
        case (.unknown, .needsPermission): return "in a call, needs permission"
        case (.unknown, .failed): return "in a call, mute button not found"
        case (.unknown, _): return "in a call, mute state unknown"
        }
    }

    public static func micProblem(_ name: String, muted: Bool) -> String {
        muted ? "⚠ Hush can't mute “\(name)”" : "⚠ “\(name)” is still muted"
    }
}
