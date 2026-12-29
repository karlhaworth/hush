public struct InputDevice: Equatable, Sendable {
    public var uid: String
    public var name: String
    /// nil when the device has no software mute switch.
    public var muted: Bool?
    /// nil when the device has no adjustable input volume.
    public var volume: Float?
    /// The default input, or currently recording.
    public var isActive: Bool

    public init(uid: String, name: String, muted: Bool?, volume: Float?, isActive: Bool) {
        self.uid = uid
        self.name = name
        self.muted = muted
        self.volume = volume
        self.isActive = isActive
    }

    var isSilent: Bool { muted == true || volume == 0 }
}

public protocol AudioInputs: Sendable {
    func devices() -> [InputDevice]
    func setMuted(_ muted: Bool, uid: String)
    func setVolume(_ volume: Float, uid: String)
}

/// How to undo what Hush did to a device.
public enum Restoration: Equatable, Codable, Sendable {
    case muteSwitch
    case volume(Float)
}

/// Persists restorations, so a crash can't leave a mic silent with no way back.
public protocol RestorationStore: Sendable {
    func load() -> [String: Restoration]
    func save(_ restorations: [String: Restoration])
}

public struct MicStatus: Equatable, Sendable {
    public var isMuted: Bool
    /// Names of active devices whose state isn't what was asked for.
    public var problems: [String]

    public init(isMuted: Bool, problems: [String] = []) {
        self.isMuted = isMuted
        self.problems = problems
    }
}

public protocol MicrophoneControlling: Sendable {
    func mute() async -> MicStatus
    func unmute() async -> MicStatus
    /// Checks that the mic is still in the state Hush left it in, and mutes newly connected devices.
    func refresh() async -> MicStatus
}

/// Mutes every input device, because a call app may record from one that isn't the default.
public actor Microphone: MicrophoneControlling {
    private let inputs: any AudioInputs
    private let store: any RestorationStore
    private var restorations: [String: Restoration]
    private var isMuted: Bool

    public init(inputs: any AudioInputs, store: any RestorationStore) {
        self.inputs = inputs
        self.store = store
        restorations = store.load()
        isMuted = !restorations.isEmpty
    }

    public func mute() -> MicStatus {
        isMuted = true
        silence(inputs.devices())
        return mutedStatus()
    }

    public func unmute() -> MicStatus {
        let connected = Set(inputs.devices().map(\.uid))
        for (uid, restoration) in restorations where connected.contains(uid) {
            switch restoration {
            case .muteSwitch: inputs.setMuted(false, uid: uid)
            case .volume(let volume): inputs.setVolume(volume, uid: uid)
            }
        }
        let touched = Set(restorations.keys)
        // Unplugged devices keep their entry, and are restored when they return.
        restorations = restorations.filter { !connected.contains($0.key) }
        store.save(restorations)
        isMuted = false
        let stuck = inputs.devices().filter { $0.isActive && touched.contains($0.uid) && $0.isSilent }
        return MicStatus(isMuted: false, problems: stuck.map(\.name))
    }

    public func refresh() -> MicStatus {
        let devices = inputs.devices()
        guard isMuted else {
            // A device that was unplugged while muted has come back.
            if devices.contains(where: { restorations[$0.uid] != nil }) { return unmute() }
            return MicStatus(isMuted: false)
        }
        // Someone else unmuted a device. Believe them instead of showing a stale "muted".
        if devices.contains(where: { restorations[$0.uid] != nil && !$0.isSilent }) { return unmute() }
        silence(devices.filter { restorations[$0.uid] == nil })
        return mutedStatus()
    }

    private func silence(_ devices: [InputDevice]) {
        for device in devices {
            if device.muted != nil {
                restorations[device.uid] = .muteSwitch
            } else if let volume = device.volume, volume > 0 {
                restorations[device.uid] = .volume(volume)
            }
        }
        // Save before touching hardware, so a crash in between is still recoverable.
        store.save(restorations)
        for device in devices {
            if device.muted != nil {
                inputs.setMuted(true, uid: device.uid)
            } else if let volume = device.volume, volume > 0 {
                inputs.setVolume(0, uid: device.uid)
            }
        }
    }

    private func mutedStatus() -> MicStatus {
        // Read back rather than trust the write: some drivers accept a mute and ignore it.
        let loud = inputs.devices().filter { $0.isActive && !$0.isSilent }
        return MicStatus(isMuted: true, problems: loud.map(\.name))
    }
}
