import AppKit
import HushCore

/// Shows the current shortcut. Click it, then press a new one. Escape cancels.
@MainActor
final class ShortcutField: NSButton {
    var combo: KeyCombo { didSet { showCombo() } }
    /// Returns whether the shortcut was accepted.
    var onRecord: ((KeyCombo) -> Bool)?
    var onRecordingChange: ((Bool) -> Void)?
    var onMessage: ((String) -> Void)?

    private(set) var isRecording = false

    init(combo: KeyCombo) {
        self.combo = combo
        super.init(frame: .zero)
        bezelStyle = .rounded
        target = self
        action = #selector(startRecording)
        showCombo()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }

    @objc func startRecording() {
        guard !isRecording else { return stopRecording() }
        isRecording = true
        window?.makeFirstResponder(self)
        onRecordingChange?(true)
        onMessage?("Include ⌃ or ⌘, or use a function key. Press Escape to cancel.")
        title = "Type shortcut…"
    }

    func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        showCombo()
        onMessage?("")
        onRecordingChange?(false)
    }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }

    override func keyDown(with event: NSEvent) {
        if !record(event) { super.keyDown(with: event) }
    }

    // ⌘ combinations arrive here instead of keyDown.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, record(event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    private func record(_ event: NSEvent) -> Bool {
        guard isRecording else { return false }
        let new = Self.combo(from: event)
        if new.keyCode == 53, new.modifiers.isEmpty {
            stopRecording()
        } else if !new.isAllowed {
            onMessage?("\(new.description) needs ⌃ or ⌘.")
        } else {
            stopRecording()
            if onRecord?(new) == true {
                combo = new
            } else {
                onMessage?("macOS did not accept \(new.description). Another app may be using it.")
            }
        }
        return true
    }

    private func showCombo() {
        title = combo.description
        setAccessibilityLabel("Mute shortcut, \(combo.description)")
    }

    static func combo(from event: NSEvent) -> KeyCombo {
        var modifiers: KeyCombo.Modifiers = []
        let flags = event.modifierFlags
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        return KeyCombo(keyCode: UInt32(event.keyCode), key: name(of: event), modifiers: modifiers)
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
