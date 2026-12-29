import AppKit
import HushCore
import Testing
@testable import Hush

@MainActor @Suite struct StatusIconTests {
    /// The background color, sampled left of the symbol.
    func background(_ indicator: HushStatus.Indicator) throws -> NSColor {
        let image = StatusIcon.image(for: indicator)
        let bitmap = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        return try #require(bitmap.colorAt(x: 3, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB))
    }

    @Test func mutedIsRedAndLiveIsGreen() throws {
        let muted = try background(.muted), live = try background(.live)
        #expect(muted.redComponent > 0.7 && muted.greenComponent < 0.35)
        #expect(live.greenComponent > 0.45 && live.redComponent < 0.35)
        #expect(muted.alphaComponent == 1 && live.alphaComponent == 1)
    }

    @Test func iconKeepsItsOwnColorsInTheMenuBar() {
        #expect(!StatusIcon.image(for: .muted).isTemplate)
        #expect(StatusIcon.image(for: .muted).accessibilityDescription == "Hush: muted")
    }
}

@MainActor @Suite struct ShortcutFieldTests {
    func key(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
    }

    @Test func recordsACombinationAndStops() throws {
        let field = ShortcutField(combo: .standard)
        var recorded: KeyCombo?
        var recording: [Bool] = []
        field.onRecord = { recorded = $0; return true }
        field.onRecordingChange = { recording.append($0) }
        field.startRecording()
        #expect(field.performKeyEquivalent(with: try key(40, "k", [.command, .control])))
        #expect(recorded?.keyCode == 40)
        #expect(recorded?.modifiers == [.command, .control])
        #expect(field.combo == recorded)
        #expect(recording == [true, false])
    }

    @Test func escapeAndRejectedKeysKeepTheOldShortcut() throws {
        let field = ShortcutField(combo: .standard)
        field.onRecord = { _ in false }
        field.startRecording()
        field.keyDown(with: try key(40, "k", []))
        #expect(field.isRecording)
        field.keyDown(with: try key(53, "\u{1B}", []))
        #expect(!field.isRecording)
        field.startRecording()
        _ = field.performKeyEquivalent(with: try key(40, "k", [.command]))
        #expect(field.combo == .standard)
    }

    @Test func preferencesOfferShortcutAndStartAtLogin() {
        let preferences = PreferencesWindow(useShortcut: { _ in true }, recordingChanged: { _ in })
        #expect(preferences.loginCheckbox.title == "Start at Login")
        #expect(preferences.shortcutField.isDescendant(of: preferences.window.contentView!))
    }
}

/// Writes pictures of the interface for a person to look at: HUSH_SNAPSHOTS=/some/folder ./scripts/test.sh
@MainActor @Suite(.enabled(if: ProcessInfo.processInfo.environment["HUSH_SNAPSHOTS"] != nil))
struct Snapshots {
    @Test func writeImages() throws {
        let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["HUSH_SNAPSHOTS"]))
        func save(_ bitmap: NSBitmapImageRep?, _ name: String) throws {
            let data = try #require(bitmap?.representation(using: .png, properties: [:]))
            try data.write(to: folder.appending(path: name + ".png"))
        }
        let sheet = NSImage(size: NSSize(width: 320, height: 80), flipped: false) { _ in
            NSColor.windowBackgroundColor.setFill()
            NSRect(x: 0, y: 0, width: 320, height: 80).fill()
            for (index, indicator) in [HushStatus.Indicator.muted, .live, .warning].enumerated() {
                StatusIcon.image(for: indicator).draw(in: NSRect(x: 12 + index * 104, y: 13, width: 78, height: 54))
            }
            return true
        }
        try save(sheet.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)), "icons")

        let preferences = PreferencesWindow(useShortcut: { _ in true }, recordingChanged: { _ in })
        let permission = PermissionWindow()
        permission.prepare(for: .slack)
        for (window, name) in [(preferences.window, "preferences"), (permission.window, "permission")] {
            let view = try #require(window.contentView)
            view.layoutSubtreeIfNeeded()
            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
            bitmap.map { view.cacheDisplay(in: view.bounds, to: $0) }
            try save(bitmap, name)
        }
    }
}
