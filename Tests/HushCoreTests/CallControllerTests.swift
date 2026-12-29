import Testing
@testable import HushCore

actor FakeUI: CallUI {
    var reading: ButtonReading
    let responds: Bool
    let hasShortcut: Bool
    private(set) var presses = 0
    private(set) var shortcuts = 0
    init(_ reading: ButtonReading, responds: Bool = true, hasShortcut: Bool = false) {
        self.reading = reading; self.responds = responds; self.hasShortcut = hasShortcut
    }
    func readButton() -> ButtonReading { reading }
    func pressButton() -> Bool {
        presses += 1
        if responds { reading = reading == .found(.muted) ? .found(.live) : .found(.muted) }
        return true
    }
    func sendShortcut() -> Bool {
        guard hasShortcut else { return false }
        shortcuts += 1
        return true
    }
}

actor FakeRemote: RemoteControl {
    var state: CallSnapshot?
    let works: Bool
    init(_ state: CallSnapshot?, works: Bool = true) { self.state = state; self.works = works }
    func snapshot() -> CallSnapshot? { state }
    func setMuted(_ muted: Bool) -> Bool {
        if works { state?.mute = muted ? .muted : .live }
        return works
    }
}

struct FakeActivity: AudioActivity {
    var current: AudioUse
    func use(by app: CallApp) -> AudioUse { current }
}

@Suite struct CallControllerTests {
    let inCall = FakeActivity(current: AudioUse(recording: true, playing: true))
    let quiet = FakeActivity(current: AudioUse(recording: false, playing: false))

    func controller(_ app: CallApp = .slack, remote: FakeRemote? = nil, ui: FakeUI, activity: FakeActivity) -> CallController {
        CallController(app: app, remote: remote, ui: ui, activity: activity, confirmationAttempts: 2, confirmationInterval: .zero)
    }

    @Test func prefersTheAppsOwnAPI() async {
        let ui = FakeUI(.found(.live))
        let sut = controller(.teams, remote: FakeRemote(CallSnapshot(inCall: true, mute: .live)), ui: ui, activity: inCall)
        #expect(await sut.setMuted(true, allowBlindToggle: true) == .confirmed)
        #expect(await ui.presses == 0)
        #expect(await sut.snapshot() == CallSnapshot(inCall: true, mute: .muted))
    }

    @Test(arguments: [nil, CallSnapshot(inCall: true, mute: .live)])
    func fallsBackToTheButtonWhenTheAPIIsGoneOrIgnoresUs(remote: CallSnapshot?) async {
        let ui = FakeUI(.found(.live))
        let sut = controller(.teams, remote: FakeRemote(remote, works: false), ui: ui, activity: inCall)
        #expect(await sut.setMuted(true, allowBlindToggle: true) == .confirmed)
        #expect(await ui.presses == 1)
    }

    @Test func neverPressesAButtonAlreadyInTheRightState() async {
        let ui = FakeUI(.found(.muted))
        let sut = controller(ui: ui, activity: inCall)
        #expect(await sut.setMuted(true, allowBlindToggle: true) == .confirmed)
        #expect(await ui.presses == 0)
    }

    @Test func admitsWhenThePressHadNoVisibleEffect() async {
        let sut = controller(ui: FakeUI(.found(.live), responds: false), activity: inCall)
        #expect(await sut.setMuted(true, allowBlindToggle: true) == .unconfirmed)
    }

    @Test func shortcutIsSentOncePerDirection() async {
        let ui = FakeUI(.notFound, hasShortcut: true)
        let sut = controller(ui: ui, activity: inCall)
        #expect(await sut.setMuted(false, allowBlindToggle: true) == .failed)
        #expect(await sut.setMuted(true, allowBlindToggle: true) == .unconfirmed)
        #expect(await sut.setMuted(true, allowBlindToggle: true) == .failed)
        #expect(await sut.setMuted(false, allowBlindToggle: true) == .unconfirmed)
        #expect(await ui.shortcuts == 2)
    }

    @Test func blindToggleNeedsPermissionFromTheCaller() async {
        let ui = FakeUI(.denied, hasShortcut: true)
        #expect(await controller(ui: ui, activity: inCall).setMuted(true, allowBlindToggle: false) == .needsPermission)
        #expect(await ui.shortcuts == 0)
    }

    @Test func noAudioMeansNoCall() async {
        #expect(await controller(ui: FakeUI(.found(.live)), activity: quiet).snapshot() == .idle)
    }

    @Test func playbackAloneIsNotACall() async {
        let playing = FakeActivity(current: AudioUse(recording: false, playing: true))
        #expect(await controller(ui: FakeUI(.notFound), activity: playing).snapshot().inCall == false)
    }
}
