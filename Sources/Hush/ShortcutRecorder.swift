import AppKit
import HushCore

/// A dialog that records the next key combination.
@MainActor
enum ShortcutRecorder {
    static func run(current: KeyCombo) -> KeyCombo? {
        let field = RecorderView(current: current)
        let alert = NSAlert()
        alert.messageText = "Press a new shortcut"
        alert.informativeText = "Include ⌃ or ⌘, or use a function key."
        alert.accessoryView = field
        let save = alert.addButton(withTitle: "Save")
        save.isEnabled = false
        // Keep Return and Escape on the buttons; the recorder passes both through.
        alert.addButton(withTitle: "Cancel")
        field.onRecord = { save.isEnabled = $0 }
        alert.window.initialFirstResponder = field
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn ? field.recorded : nil
    }
}

private final class RecorderView: NSTextField {
    var onRecord: ((Bool) -> Void)?
    private(set) var recorded: KeyCombo?

    init(current: KeyCombo) {
        super.init(frame: NSRect(x: 0, y: 0, width: 220, height: 28))
        stringValue = current.description
        isEditable = false
        isSelectable = false
        alignment = .center
        font = .systemFont(ofSize: 18)
        setAccessibilityLabel("Shortcut")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        if !record(event) { super.keyDown(with: event) }
    }

    // ⌘ combinations arrive here instead of keyDown.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        event.type == .keyDown && record(event)
    }

    private func record(_ event: NSEvent) -> Bool {
        var modifiers: KeyCombo.Modifiers = []
        let flags = event.modifierFlags
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        let isReturnEscapeOrTab = [36, 53, 48].contains(event.keyCode)
        if modifiers.isEmpty, isReturnEscapeOrTab { return false }

        let combo = KeyCombo(keyCode: UInt32(event.keyCode), key: Self.name(of: event), modifiers: modifiers)
        recorded = combo.isAllowed ? combo : nil
        stringValue = combo.isAllowed ? combo.description : "\(combo.description) can't be used"
        onRecord?(combo.isAllowed)
        return true
    }

    private static func name(of event: NSEvent) -> String {
        let named: [UInt16: String] = [
            49: "Space", 36: "↩", 48: "⇥", 51: "⌫", 53: "⎋", 117: "⌦",
            123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        ]
        if let name = named[event.keyCode] { return name }
        let text = event.characters(byApplyingModifiers: []) ?? ""
        if let scalar = text.unicodeScalars.first, (0xF704...0xF726).contains(scalar.value) {
            return "F\(scalar.value - 0xF703)"
        }
        return text.isEmpty ? "Key \(event.keyCode)" : text.uppercased()
    }
}
