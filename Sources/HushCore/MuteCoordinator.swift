public struct HushStatus: Equatable, Sendable {
    public var isMuted = false
    public var connections: [CallApp: AppConnection] = [:]
    public var calls: [CallApp: CallSnapshot] = [:]
    public var outcomes: [CallApp: MuteOutcome] = [:]
    public var micProblems: [String] = []

    public init() {}

    public enum Indicator: Sendable { case muted, live, warning }

    /// Never `.muted` while a microphone in use is still audible.
    public var indicator: Indicator {
        if !micProblems.isEmpty { return .warning }
        return isMuted ? .muted : .live
    }
}

/// Keeps the microphone and the call apps in step.
@MainActor
public final class MuteCoordinator {
    public private(set) var status = HushStatus() {
        didSet { if status != oldValue { onChange?(status) } }
    }
    public var onChange: ((HushStatus) -> Void)?
    /// Explains each change, for diagnostics.
    public var onEvent: ((String) -> Void)?

    private let mic: any MicrophoneControlling
    private let controllers: [any CallControlling]
    private var micMuted = false
    /// Apps that Hush muted. Only these are unmuted again when several calls are open.
    private var silenced: Set<CallApp> = []
    /// Apps that have shown "muted" since the last change. Only these can report an unmute.
    private var seenMuted: Set<CallApp> = []
    /// Apps that showed "not muted" once since then. A second reading in a row confirms it.
    private var maybeUnmuted: Set<CallApp> = []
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
            maybeUnmuted = []
            seenMuted = Set(status.calls.filter { $0.value.mute == .muted }.keys)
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
        let connections = await connections()
        // A press during those awaits makes these readings stale.
        guard !isApplying, generation == started else { return }

        status.connections = connections
        let previous = status.calls
        micMuted = micStatus.isMuted

        for name in micStatus.remuted { onEvent?("something unmuted \(name); muted it again") }

        if micMuted {
            if let app = appUnmutedByUser(in: calls) {
                // The user clicked unmute in the call, so the mic has to follow.
                onEvent?("unmuted, because \(app.displayName) was unmuted")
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
                onEvent?("joined a call while muted")
                await set(muted: true)
                return
            }
        }
        publish(calls: calls, micProblems: micStatus.problems, outcomes: status.outcomes)
    }

    private func appUnmutedByUser(in calls: [CallApp: CallSnapshot]) -> CallApp? {
        for app in controllers.map(\.app) {
            guard let call = calls[app], call.inCall else {
                seenMuted.remove(app)
                maybeUnmuted.remove(app)
                continue
            }
            switch call.mute {
            case .muted:
                seenMuted.insert(app)
                maybeUnmuted.remove(app)
            case .live where seenMuted.contains(app):
                // One odd reading, such as while a window redraws, must not open the mic.
                if !maybeUnmuted.insert(app).inserted { return app }
            case .live, .unknown:
                maybeUnmuted.remove(app)
            }
        }
        return nil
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
            let outcome = await controller.setMuted(true)
            outcomes[controller.app] = outcome
            if outcome == .confirmed || outcome == .unconfirmed { silenced.insert(controller.app) }
        }
        publish(calls: await snapshots(), micProblems: micStatus.problems, outcomes: outcomes)
        report("muted", outcomes)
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
            outcomes[controller.app] = await controller.setMuted(false)
        }
        let micStatus = await mic.unmute()
        micMuted = false
        silenced = []
        publish(calls: await snapshots(), micProblems: micStatus.problems, outcomes: outcomes)
        report("unmuted", outcomes)
    }

    private func report(_ change: String, _ outcomes: [CallApp: MuteOutcome]) {
        let details = controllers.compactMap { controller in
            outcomes[controller.app].map { "\(controller.app.displayName) \($0)" }
        }
        onEvent?(([change + " by Hush"] + details).joined(separator: ", "))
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

    private func connections() async -> [CallApp: AppConnection] {
        var result: [CallApp: AppConnection] = [:]
        for controller in controllers { result[controller.app] = await controller.connection() }
        return result
    }

    private func publish(calls: [CallApp: CallSnapshot], micProblems: [String], outcomes: [CallApp: MuteOutcome]) {
        let active = calls.values.filter(\.inCall)
        var next = HushStatus()
        next.connections = status.connections
        next.isMuted = micMuted || (!active.isEmpty && active.allSatisfy { $0.mute == .muted })
        next.calls = calls
        next.micProblems = micProblems
        next.outcomes = outcomes.filter { calls[$0.key]?.inCall == true }
        status = next
    }
}
