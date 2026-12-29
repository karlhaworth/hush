public struct HushStatus: Equatable, Sendable {
    public var isMuted = false
    public var calls: [CallApp: CallSnapshot] = [:]
    public var outcomes: [CallApp: MuteOutcome] = [:]
    public var micProblems: [String] = []

    public init() {}

    /// Something may still be audible, or an app may not match what the icon shows.
    public var needsAttention: Bool {
        !micProblems.isEmpty || outcomes.contains { app, outcome in
            calls[app]?.inCall == true && (outcome == .failed || outcome == .needsPermission)
        }
    }
}

/// Keeps the microphone and the call apps in step.
@MainActor
public final class MuteCoordinator {
    public private(set) var status = HushStatus() {
        didSet { if status != oldValue { onChange?(status) } }
    }
    public var onChange: ((HushStatus) -> Void)?

    private let mic: any MicrophoneControlling
    private let controllers: [any CallControlling]
    private var micMuted = false
    /// Apps that Hush muted. Only these are unmuted again when several calls are open.
    private var silenced: Set<CallApp> = []
    private var requested: Bool?
    private var isApplying = false
    private var generation = 0

    public init(mic: any MicrophoneControlling, controllers: [any CallControlling]) {
        self.mic = mic
        self.controllers = controllers
    }

    /// Flips the state. Presses made while one is being applied are folded into the final state.
    public func toggle() async {
        await set(muted: !(requested ?? status.isMuted))
    }

    public func set(muted: Bool) async {
        requested = muted
        guard !isApplying else { return }
        isApplying = true
        while let target = requested {
            generation += 1
            if target { await applyMute() } else { await applyUnmute() }
            if requested == target { requested = nil }
        }
        isApplying = false
    }

    /// Picks up changes made elsewhere. Call regularly.
    public func refresh() async {
        guard !isApplying else { return }
        let started = generation
        let micStatus = await mic.refresh()
        let calls = await snapshots()
        // A press during those awaits makes these readings stale.
        guard !isApplying, generation == started else { return }

        let previous = status.calls
        micMuted = micStatus.isMuted

        if micMuted {
            let unmutedInApp = controllers.contains { controller in
                previous[controller.app]?.mute == .muted && calls[controller.app]?.mute == .live
            }
            if unmutedInApp {
                // The user clicked unmute in the call, so the mic has to follow.
                let result = await mic.unmute()
                guard !isApplying, generation == started else { return }
                micMuted = false
                silenced = []
                publish(calls: calls, micProblems: result.problems, outcomes: [:])
                return
            }
            let joinedLive = calls.contains { app, call in
                call.inCall && call.mute == .live && previous[app]?.inCall != true
            }
            if joinedLive {
                await set(muted: true)
                return
            }
        }
        publish(calls: calls, micProblems: micStatus.problems, outcomes: status.outcomes)
    }

    /// Gives the mic back before quitting. Call apps keep their own mute state.
    public func shutDown() async {
        generation += 1
        _ = await mic.unmute()
    }

    private func applyMute() async {
        // The mic comes first: it is instant, and it covers for a slow or failing app.
        let micStatus = await mic.mute()
        micMuted = true
        let before = await snapshots()
        var outcomes: [CallApp: MuteOutcome] = [:]
        for controller in controllers {
            guard let call = before[controller.app], call.inCall, call.mute != .muted else { continue }
            if call.mute == .unknown, silenced.contains(controller.app) { continue }
            // A blind toggle could unmute the app, which is only safe while the mic is silent.
            let outcome = await controller.setMuted(true, allowBlindToggle: micStatus.problems.isEmpty)
            outcomes[controller.app] = outcome
            if outcome == .confirmed || outcome == .unconfirmed { silenced.insert(controller.app) }
        }
        publish(calls: await snapshots(), micProblems: micStatus.problems, outcomes: outcomes)
    }

    private func applyUnmute() async {
        let before = await snapshots()
        var outcomes: [CallApp: MuteOutcome] = [:]
        let ours = silenced.filter { before[$0]?.inCall == true }
        for controller in controllers {
            guard let call = before[controller.app], call.inCall, call.mute != .live else { continue }
            let isOurs = ours.contains(controller.app)
            // With nothing of ours to undo, the user means the call that they muted by hand.
            guard isOurs || (ours.isEmpty && call.mute == .muted) else { continue }
            outcomes[controller.app] = await controller.setMuted(false, allowBlindToggle: isOurs)
        }
        let micStatus = await mic.unmute()
        micMuted = false
        silenced = []
        publish(calls: await snapshots(), micProblems: micStatus.problems, outcomes: outcomes)
    }

    private func snapshots() async -> [CallApp: CallSnapshot] {
        await withTaskGroup(of: (CallApp, CallSnapshot).self) { group in
            for controller in controllers {
                group.addTask { (controller.app, await controller.snapshot()) }
            }
            var result: [CallApp: CallSnapshot] = [:]
            for await (app, call) in group { result[app] = call }
            return result
        }
    }

    private func publish(calls: [CallApp: CallSnapshot], micProblems: [String], outcomes: [CallApp: MuteOutcome]) {
        let active = calls.values.filter(\.inCall)
        var next = HushStatus()
        next.isMuted = micMuted || (!active.isEmpty && active.allSatisfy { $0.mute == .muted })
        next.calls = calls
        next.micProblems = micProblems
        next.outcomes = outcomes.filter { calls[$0.key]?.inCall == true }
        status = next
    }
}
