import CoreAudio
import Foundation
import HushCore

/// Typed access to CoreAudio's property API.
enum AudioProperty {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector, input: Bool = false) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
    }

    static func list(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, input: Bool = false) -> [AudioObjectID] {
        var address = address(selector, input: input)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    static func value<T: BitwiseCopyable>(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector, input: Bool = false, initial: T
    ) -> T? {
        var address = address(selector, input: input)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    static func isSettable(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, input: Bool) -> Bool {
        var address = address(selector, input: input)
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(object, &address)
            && AudioObjectIsPropertySettable(object, &address, &settable) == noErr
            && settable.boolValue
    }

    static func set<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, input: Bool, to new: T) {
        var address = address(selector, input: input)
        var value = new
        AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value)
    }
}

public struct CoreAudioInputs: AudioInputs {
    public init() {}

    public func devices() -> [InputDevice] {
        let standard = AudioProperty.value(
            AudioProperty.system, kAudioHardwarePropertyDefaultInputDevice, initial: AudioObjectID(0))
        return inputIDs().compactMap { id in
            guard let uid = AudioProperty.string(id, kAudioDevicePropertyDeviceUID) else { return nil }
            let canMute = AudioProperty.isSettable(id, kAudioDevicePropertyMute, input: true)
            let canSetVolume = AudioProperty.isSettable(id, kAudioDevicePropertyVolumeScalar, input: true)
            let running = AudioProperty.value(id, kAudioDevicePropertyDeviceIsRunningSomewhere, initial: UInt32(0))
            // A headset's output side also counts as "running", so ask only about devices that record.
            let recording = running == 1 && isRecorded(id)
            return InputDevice(
                uid: uid,
                name: AudioProperty.string(id, kAudioObjectPropertyName) ?? uid,
                muted: canMute
                    ? AudioProperty.value(id, kAudioDevicePropertyMute, input: true, initial: UInt32(0)).map { $0 != 0 }
                    : nil,
                volume: canSetVolume
                    ? AudioProperty.value(id, kAudioDevicePropertyVolumeScalar, input: true, initial: Float32(0))
                    : nil,
                isActive: id == standard || recording)
        }
    }

    public func setMuted(_ muted: Bool, uid: String) {
        guard let id = id(of: uid) else { return }
        AudioProperty.set(id, kAudioDevicePropertyMute, input: true, to: UInt32(muted ? 1 : 0))
    }

    public func setVolume(_ volume: Float, uid: String) {
        guard let id = id(of: uid) else { return }
        AudioProperty.set(id, kAudioDevicePropertyVolumeScalar, input: true, to: Float32(volume))
    }

    private func inputIDs() -> [AudioObjectID] {
        AudioProperty.list(AudioProperty.system, kAudioHardwarePropertyDevices)
            .filter { !AudioProperty.list($0, kAudioDevicePropertyStreams, input: true).isEmpty && !isContinuity($0) }
    }

    /// An iPhone used as a microphone. macOS offers no way to mute it, so Hush leaves it out entirely.
    private func isContinuity(_ device: AudioObjectID) -> Bool {
        let transport = AudioProperty.value(device, kAudioDevicePropertyTransportType, initial: UInt32(0))
        return transport == kAudioDeviceTransportTypeContinuityCaptureWired
            || transport == kAudioDeviceTransportTypeContinuityCaptureWireless
    }

    private func id(of uid: String) -> AudioObjectID? {
        inputIDs().first { AudioProperty.string($0, kAudioDevicePropertyDeviceUID) == uid }
    }

    private func isRecorded(_ device: AudioObjectID) -> Bool {
        AudioProperty.list(AudioProperty.system, kAudioHardwarePropertyProcessObjectList).contains { process in
            AudioProperty.value(process, kAudioProcessPropertyIsRunningInput, initial: UInt32(0)) == 1
                && AudioProperty.list(process, kAudioProcessPropertyDevices, input: true).contains(device)
        }
    }
}

/// Finds out which call apps are using audio. This needs no permission from the user.
public struct CoreAudioActivity: AudioActivity {
    public init() {}

    public func use(by app: CallApp) -> AudioUse {
        var use = AudioUse(recording: false, playing: false)
        for process in AudioProperty.list(AudioProperty.system, kAudioHardwarePropertyProcessObjectList) {
            guard let bundleID = AudioProperty.string(process, kAudioProcessPropertyBundleID),
                  app.owns(bundleID: bundleID) else { continue }
            if AudioProperty.value(process, kAudioProcessPropertyIsRunningInput, initial: UInt32(0)) == 1 { use.recording = true }
            if AudioProperty.value(process, kAudioProcessPropertyIsRunningOutput, initial: UInt32(0)) == 1 { use.playing = true }
        }
        return use
    }
}

public final class DefaultsRestorationStore: RestorationStore, @unchecked Sendable {
    // UserDefaults is thread-safe.
    private let defaults: UserDefaults
    private let key = "microphoneRestorations"

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func load() -> [String: Restoration] {
        guard let data = defaults.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([String: Restoration].self, from: data)) ?? [:]
    }

    public func save(_ restorations: [String: Restoration]) {
        defaults.set(try? JSONEncoder().encode(restorations), forKey: key)
    }
}
