import Foundation
import Testing
@testable import HushCore

final class FakeInputs: AudioInputs, @unchecked Sendable {
    private let lock = NSLock()
    private var list: [InputDevice]
    /// Devices that accept writes and ignore them.
    let stubborn: Set<String>
    init(_ list: [InputDevice], stubborn: Set<String> = []) { self.list = list; self.stubborn = stubborn }

    func devices() -> [InputDevice] { lock.withLock { list } }
    func setMuted(_ muted: Bool, uid: String) { edit(uid) { $0.muted = muted } }
    func setVolume(_ volume: Float, uid: String) { edit(uid) { $0.volume = volume } }
    func replace(_ new: [InputDevice]) { lock.withLock { list = new } }
    private func edit(_ uid: String, _ change: (inout InputDevice) -> Void) {
        lock.withLock {
            guard !stubborn.contains(uid), let i = list.firstIndex(where: { $0.uid == uid }) else { return }
            change(&list[i])
        }
    }
}

final class FakeStore: RestorationStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: [String: Restoration]
    init(_ value: [String: Restoration] = [:]) { self.value = value }
    func load() -> [String: Restoration] { lock.withLock { value } }
    func save(_ restorations: [String: Restoration]) { lock.withLock { value = restorations } }
}

@Suite struct MicrophoneTests {
    let switchable = InputDevice(uid: "a", name: "Built-in", muted: false, volume: 0.6, isActive: true)
    let volumeOnly = InputDevice(uid: "b", name: "USB", muted: nil, volume: 0.4, isActive: false)
    let fixed = InputDevice(uid: "c", name: "iPhone", muted: nil, volume: nil, isActive: true)

    @Test func mutesEveryDeviceThenRestoresExactly() async {
        let inputs = FakeInputs([switchable, volumeOnly]), store = FakeStore()
        let mic = Microphone(inputs: inputs, store: store)
        #expect(await mic.mute() == MicStatus(isMuted: true))
        #expect(inputs.devices().map(\.isSilent) == [true, true])
        #expect(await mic.unmute() == MicStatus(isMuted: false))
        #expect(inputs.devices() == [switchable, volumeOnly])
        #expect(store.load().isEmpty)
    }

    @Test func mutingTwiceKeepsTheOriginalVolume() async {
        let inputs = FakeInputs([volumeOnly])
        let mic = Microphone(inputs: inputs, store: FakeStore())
        _ = await mic.mute()
        _ = await mic.mute()
        _ = await mic.unmute()
        #expect(inputs.devices() == [volumeOnly])
    }

    @Test func reportsAnActiveDeviceItCannotMute() async {
        let mic = Microphone(inputs: FakeInputs([switchable, fixed]), store: FakeStore())
        #expect(await mic.mute().problems == ["iPhone"])
    }

    @Test func doesNotTrustADriverThatIgnoresMute() async {
        let mic = Microphone(inputs: FakeInputs([switchable], stubborn: ["a"]), store: FakeStore())
        #expect(await mic.mute().problems == ["Built-in"])
    }

    @Test func ignoresAnUnmutableDeviceNobodyIsUsing() async {
        var idle = fixed
        idle.isActive = false
        let mic = Microphone(inputs: FakeInputs([idle]), store: FakeStore())
        #expect(await mic.mute().problems.isEmpty)
    }

    @Test func refreshMutesANewlyConnectedDevice() async {
        let inputs = FakeInputs([switchable])
        let mic = Microphone(inputs: inputs, store: FakeStore())
        _ = await mic.mute()
        inputs.replace(inputs.devices() + [volumeOnly])
        #expect(await mic.refresh() == MicStatus(isMuted: true))
        #expect(inputs.devices().last?.volume == 0)
    }

    @Test func staysMutedWhenAnotherAppRaisesTheVolume() async {
        // Call apps adjust the input volume by themselves.
        let inputs = FakeInputs([volumeOnly])
        let mic = Microphone(inputs: inputs, store: FakeStore())
        _ = await mic.mute()
        inputs.setVolume(0.9, uid: "b")
        #expect(await mic.refresh().isMuted)
        #expect(inputs.devices().first?.volume == 0)
        _ = await mic.unmute()
        #expect(inputs.devices() == [volumeOnly])
    }

    @Test func staysMutedWhenAnotherAppFlipsTheMuteSwitch() async {
        let inputs = FakeInputs([switchable])
        let mic = Microphone(inputs: inputs, store: FakeStore())
        _ = await mic.mute()
        inputs.setMuted(false, uid: "a")
        #expect(await mic.refresh().isMuted)
        #expect(inputs.devices().first?.muted == true)
    }

    @Test func zeroVolumeDoesNotCountAsMutedWhenThereIsASwitch() async {
        var quiet = switchable
        quiet.volume = 0
        let inputs = FakeInputs([quiet])
        let mic = Microphone(inputs: inputs, store: FakeStore())
        _ = await mic.mute()
        inputs.setMuted(false, uid: "a")
        _ = await mic.refresh()
        #expect(inputs.devices().first?.muted == true)
        _ = await mic.unmute()
        #expect(inputs.devices() == [quiet])
    }

    @Test func aVirtualDeviceThatIgnoresMuteDoesNotUnmuteTheRest() async {
        let virtual = InputDevice(uid: "v", name: "Virtual", muted: false, volume: nil, isActive: false)
        let inputs = FakeInputs([switchable, virtual], stubborn: ["v"])
        let mic = Microphone(inputs: inputs, store: FakeStore())
        _ = await mic.mute()
        #expect(await mic.refresh() == MicStatus(isMuted: true))
        #expect(inputs.devices().first?.muted == true)
    }

    @Test func recoversAfterACrash() async {
        var silent = volumeOnly
        silent.volume = 0
        let inputs = FakeInputs([silent])
        let mic = Microphone(inputs: inputs, store: FakeStore(["b": .volume(0.4)]))
        #expect(await mic.refresh().isMuted)
        _ = await mic.unmute()
        #expect(inputs.devices() == [volumeOnly])
    }

    @Test func restoresADeviceThatWasUnpluggedWhileMuted() async {
        let inputs = FakeInputs([switchable, volumeOnly])
        let mic = Microphone(inputs: inputs, store: FakeStore())
        _ = await mic.mute()
        let silent = inputs.devices()
        inputs.replace([silent[0]])
        _ = await mic.unmute()
        inputs.replace([switchable, silent[1]])
        _ = await mic.refresh()
        #expect(inputs.devices() == [switchable, volumeOnly])
    }
}
