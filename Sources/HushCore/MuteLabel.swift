/// Reads a call app's mute state from its mute button's label.
/// The label names the action, so a button that says "Unmute" means the app is muted.
public enum MuteLabel {
    private static let objects: Set<String> = ["mic", "microphone", "yourself", "my mic", "my microphone"]

    public static func state(of label: String, in app: CallApp) -> MuteState? {
        // Drop trailing shortcut hints: "Mute mic (⌘⇧M)" and "Mute mic ⌘ ⇧ M" both become "mute mic".
        let words = label
            .prefix { $0.isLetter || $0.isWhitespace }
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
        guard let verb = words.first else { return nil }

        let state: MuteState
        switch verb {
        case "mute": state = .live
        case "unmute": state = .muted
        default: return nil
        }

        let object = words.dropFirst().joined(separator: " ")
        // Slack also uses a bare "Mute" for channels, so only Teams may omit the object.
        if object.isEmpty { return app == .teams ? state : nil }
        return objects.contains(object) ? state : nil
    }
}
