/// A global shortcut. `keyCode` is a macOS virtual key code; `key` is what to show for it.
public struct KeyCombo: Codable, Equatable, Sendable {
    public struct Modifiers: OptionSet, Codable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1)
        public static let option = Modifiers(rawValue: 2)
        public static let shift = Modifiers(rawValue: 4)
        public static let command = Modifiers(rawValue: 8)
    }

    public var keyCode: UInt32
    public var key: String
    public var modifiers: Modifiers

    public init(keyCode: UInt32, key: String, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.key = key
        self.modifiers = modifiers
    }

    public static let standard = KeyCombo(keyCode: 46, key: "M", modifiers: [.control, .option])

    private static let functionKeyCodes: Set<UInt32> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]

    /// A global shortcut takes the key away from every app, so plain typing keys need ⌃ or ⌘.
    public var isAllowed: Bool {
        // Slack's own mute shortcut, which Hush sends to Slack.
        if keyCode == 49, modifiers == [.command, .shift] { return false }
        return Self.functionKeyCodes.contains(keyCode)
            || modifiers.contains(.control) || modifiers.contains(.command)
    }

    public var description: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + key
    }
}
