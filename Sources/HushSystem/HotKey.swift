import Carbon.HIToolbox
import HushCore

/// A system-wide shortcut. Carbon's hot key API needs no Accessibility permission.
@MainActor
public final class HotKey {
    private static let signature: OSType = 0x4855_5348  // "HUSH"

    private let action: @MainActor () -> Void
    private var handler: EventHandlerRef?
    private var registration: EventHotKeyRef?

    public init(action: @escaping @MainActor () -> Void) {
        self.action = action
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, _, context in
                guard let context else { return OSStatus(eventNotHandledErr) }
                // Carbon delivers hot key events on the main thread.
                let address = UInt(bitPattern: context)
                MainActor.assumeIsolated {
                    Unmanaged<HotKey>.fromOpaque(UnsafeRawPointer(bitPattern: address)!).takeUnretainedValue().action()
                }
                return noErr
            },
            1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    isolated deinit {
        unregister()
        if let handler { RemoveEventHandler(handler) }
    }

    /// Replaces the current shortcut. Returns false if macOS refuses it.
    public func register(_ combo: KeyCombo) -> Bool {
        unregister()
        var modifiers = 0
        if combo.modifiers.contains(.control) { modifiers |= controlKey }
        if combo.modifiers.contains(.option) { modifiers |= optionKey }
        if combo.modifiers.contains(.shift) { modifiers |= shiftKey }
        if combo.modifiers.contains(.command) { modifiers |= cmdKey }
        let status = RegisterEventHotKey(
            combo.keyCode, UInt32(modifiers), EventHotKeyID(signature: Self.signature, id: 1),
            GetEventDispatcherTarget(), 0, &registration)
        return status == noErr
    }

    public func unregister() {
        if let registration { UnregisterEventHotKey(registration) }
        registration = nil
    }
}
