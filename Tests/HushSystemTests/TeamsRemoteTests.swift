import Foundation
import HushCore
import Network
import Testing
@testable import HushSystem

/// Stands in for Teams: a real WebSocket server on a free local port.
final class FakeTeams: @unchecked Sendable {
    private let queue = DispatchQueue(label: "fake-teams")
    private let listener: NWListener
    private var connections: [NWConnection] = []
    private var received: [String] = []
    private let obeys: Bool

    init(obeys: Bool = true) throws {
        self.obeys = obeys
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        parameters.defaultProtocolStack.applicationProtocols.insert(NWProtocolWebSocket.Options(), at: 0)
        listener = try NWListener(using: parameters)
    }

    func start() async throws -> Int {
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connections.append(connection)
            connection.start(queue: queue)
            send(#"{"tokenRefresh":"token-1"}"#, on: connection)
            send(#"{"meetingUpdate":{"meetingState":{"isMuted":false,"isInMeeting":true}}}"#, on: connection)
            receive(on: connection)
        }
        listener.start(queue: queue)
        for _ in 0..<200 {
            if let port = listener.port?.rawValue, port != 0 { return Int(port) }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CancellationError()
    }

    var commands: [String] { queue.sync { received } }

    func stop() {
        queue.sync {
            connections.forEach { $0.cancel() }
            listener.cancel()
        }
    }

    private func receive(on connection: NWConnection) {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self, error == nil, let data else { return }
            let text = String(decoding: data, as: UTF8.self)
            received.append(text)
            if obeys {
                let muted = text.contains(#""action":"mute""#)
                send(#"{"meetingUpdate":{"meetingState":{"isMuted":\#(muted)}}}"#, on: connection)
            }
            receive(on: connection)
        }
    }

    private func send(_ text: String, on connection: NWConnection) {
        let context = NWConnection.ContentContext(
            identifier: "text", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
        connection.send(content: Data(text.utf8), contentContext: context, completion: .idempotent)
    }
}

final class MemoryTokens: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var token: String?
    func load() -> String? { lock.withLock { token } }
    func save(_ token: String) { lock.withLock { self.token = token } }
}

@Suite struct TeamsRemoteTests {
    func eventually(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<200 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    @Test func readsStateStoresTokenAndMutes() async throws {
        let teams = try FakeTeams(), tokens = MemoryTokens()
        let port = try await teams.start()
        defer { teams.stop() }
        let sut = TeamsRemote(port: port, tokens: tokens, appVersion: "1", isTeamsRunning: { true })
        #expect(await eventually { await sut.snapshot() == CallSnapshot(inCall: true, mute: .live) })
        #expect(tokens.load() == "token-1")
        #expect(await sut.isConnected())
        #expect(await sut.setMuted(true))
        #expect(await sut.snapshot() == CallSnapshot(inCall: true, mute: .muted))
        #expect(await sut.setMuted(false))
        #expect(teams.commands.count == 2)
    }

    @Test func reportsFailureWhenTeamsIgnoresTheCommand() async throws {
        let teams = try FakeTeams(obeys: false)
        let port = try await teams.start()
        defer { teams.stop() }
        let sut = TeamsRemote(port: port, tokens: MemoryTokens(), appVersion: "1", isTeamsRunning: { true })
        #expect(await eventually { await sut.snapshot() != nil })
        #expect(await sut.setMuted(true) == false)
    }

    @Test func forgetsTheMeetingWhenTheConnectionDrops() async throws {
        let teams = try FakeTeams()
        let port = try await teams.start()
        let sut = TeamsRemote(port: port, tokens: MemoryTokens(), appVersion: "1", isTeamsRunning: { true })
        #expect(await eventually { await sut.snapshot() != nil })
        teams.stop()
        #expect(await eventually { await sut.snapshot() == nil })
        #expect(await !sut.isConnected())
    }

    @Test func staysAwayFromThePortWhenTeamsIsNotRunning() async throws {
        let teams = try FakeTeams(), tokens = MemoryTokens()
        let port = try await teams.start()
        defer { teams.stop() }
        let sut = TeamsRemote(port: port, tokens: tokens, appVersion: "1", isTeamsRunning: { false })
        #expect(await sut.snapshot() == nil)
        try await Task.sleep(for: .milliseconds(100))
        #expect(tokens.load() == nil)
    }
}
