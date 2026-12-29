import Testing
@testable import HushCore

actor FakeUI: CallUI {
    var reading: ButtonReading
    let responds: Bool
    private(set) var presses = 0
    let link: AppConnection
    init(_ reading: ButtonReading, responds: Bool = true, link: AppConnection = .connected) {
        self.reading = reading; self.responds = responds; self.link = link
    }
    func connection() -> AppConnection { link }
    func readButton(searchNow: Bool) -> ButtonReading { reading }
    func pressButton() -> Bool {
        presses += 1
        if responds { reading = reading == .found(.muted) ? .found(.live) : .found(.muted) }
        return true
    }
}

actor FakeRemote: RemoteControl {
    var state: CallSnapshot?
    let works: Bool
    init(_ state: CallSnapshot?, works: Bool = true) { self.state = state; self.works = works }
    func isConnected() -> Bool { state != nil }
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
        #expect(await sut.setMuted(true) == .confirmed)
        #expect(await ui.presses == 0)
        #expect(await sut.snapshot() == CallSnapshot(inCall: true, mute: .muted))
    }

    @Test(arguments: [nil, CallSnapshot(inCall: true, mute: .live)])
    func fallsBackToTheButtonWhenTheAPIIsGoneOrIgnoresUs(remote: CallSnapshot?) async {
        let ui = FakeUI(.found(.live))
        let sut = controller(.teams, remote: FakeRemote(remote, works: false), ui: ui, activity: inCall)
        #expect(await sut.setMuted(true) == .confirmed)
        #expect(await ui.presses == 1)
    }

    @Test func neverPressesAButtonAlreadyInTheRightState() async {
        let ui = FakeUI(.found(.muted))
        let sut = controller(ui: ui, activity: inCall)
        #expect(await sut.setMuted(true) == .confirmed)
        #expect(await ui.presses == 0)
    }

    @Test func admitsWhenThePressHadNoVisibleEffect() async {
        let sut = controller(ui: FakeUI(.found(.live), responds: false), activity: inCall)
        #expect(await sut.setMuted(true) == .unconfirmed)
    }

    @Test func saysWhyItCouldNotMute() async {
        #expect(await controller(ui: FakeUI(.denied), activity: inCall).setMuted(true) == .needsPermission)
        #expect(await controller(ui: FakeUI(.notFound), activity: inCall).setMuted(true) == .failed)
    }

    @Test func connectionReportsTheBestRouteToAnOpenApp() async {
        let api = FakeRemote(.idle), offline = FakeRemote(nil)
        #expect(await controller(.teams, remote: api, ui: FakeUI(.notFound), activity: quiet).connection() == .connectedByAPI)
        #expect(await controller(.teams, remote: api, ui: FakeUI(.denied, link: .needsPermission), activity: quiet).connection() == .connectedByAPI)
        #expect(await controller(.teams, remote: offline, ui: FakeUI(.notFound), activity: quiet).connection() == .connected)
        #expect(await controller(.teams, remote: api, ui: FakeUI(.notFound, link: .notOpen), activity: quiet).connection() == .notOpen)
    }

    @Test func noAudioMeansNoCall() async {
        #expect(await controller(ui: FakeUI(.found(.live)), activity: quiet).snapshot() == .idle)
    }

    @Test func playbackAloneIsNotACall() async {
        let playing = FakeActivity(current: AudioUse(recording: false, playing: true))
        #expect(await controller(ui: FakeUI(.notFound), activity: playing).snapshot().inCall == false)
    }
}
