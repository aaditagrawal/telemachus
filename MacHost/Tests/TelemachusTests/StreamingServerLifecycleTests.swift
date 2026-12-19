import XCTest
import Foundation
import Network
@testable import Telemachus

final class StreamingServerLifecycleTests: XCTestCase {
    private let queue = DispatchQueue(
        label: "StreamingServerLifecycleTests",
        qos: .userInitiated
    )

    func testSecondListenerReportsPortConflict() throws {
        let port = testPort(offset: 1)
        let first = StreamingServer(port: port)
        let second = StreamingServer(port: port)
        defer {
            first.stop()
            second.stop()
        }

        try first.start()
        XCTAssertThrowsError(try second.start(timeout: 1))
    }

    func testFragmentedWirelessHandshakeIsAccepted() throws {
        let port = testPort(offset: 2)
        let token = Data(repeating: 0xA5, count: 32)
        let server = StreamingServer(
            port: port,
            mode: .wireless(authToken: token)
        )
        defer { server.stop() }

        let paired = expectation(description: "fragmented handshake accepted")
        server.onWirelessClientPaired = { name in
            XCTAssertEqual(name, "Test tablet")
            paired.fulfill()
        }
        try server.start()

        let client = try readyClient(port: port)
        defer { client.cancel() }
        let request = handshakeRequest(token: token, name: "Test tablet")
        for (index, byte) in request.enumerated() {
            queue.asyncAfter(deadline: .now() + .milliseconds(index)) {
                client.send(
                    content: Data([byte]),
                    completion: .contentProcessed { _ in }
                )
            }
        }

        wait(for: [paired], timeout: 2)
    }

    func testUnauthenticatedCandidateDoesNotEvictActiveClient() throws {
        let port = testPort(offset: 3)
        let token = Data(repeating: 0x5A, count: 32)
        let server = StreamingServer(
            port: port,
            mode: .wireless(authToken: token)
        )
        defer { server.stop() }

        let connected = expectation(description: "legitimate client connected")
        let disconnected = expectation(description: "active client disconnected")
        disconnected.isInverted = true
        server.onClientConnected = { connected.fulfill() }
        server.onClientDisconnected = { disconnected.fulfill() }
        try server.start()

        let legitimate = try readyClient(port: port)
        defer { legitimate.cancel() }
        legitimate.send(
            content: handshakeRequest(token: token, name: "Legitimate"),
            completion: .contentProcessed { _ in }
        )
        wait(for: [connected], timeout: 2)

        let rogue = try readyClient(port: port)
        defer { rogue.cancel() }
        rogue.send(content: Data([0x00]), completion: .contentProcessed { _ in })

        wait(for: [disconnected], timeout: 0.5)
    }

    func testIncompleteHandshakeTimesOut() throws {
        let port = testPort(offset: 6)
        let server = StreamingServer(
            port: port,
            mode: .wireless(authToken: Data(repeating: 0x45, count: 32))
        )
        defer { server.stop() }
        try server.start()

        let client = try readyClient(port: port)
        defer { client.cancel() }
        let closed = expectation(description: "incomplete handshake closed")
        client.receive(minimumIncompleteLength: 1, maximumLength: 1) {
            _, _, isComplete, error in
            if isComplete || error != nil {
                closed.fulfill()
            }
        }
        wait(for: [closed], timeout: 4)
    }

    func testTokenRotationDisconnectsAuthenticatedClient() throws {
        let port = testPort(offset: 4)
        let token = Data(repeating: 0x12, count: 32)
        let server = StreamingServer(
            port: port,
            mode: .wireless(authToken: token)
        )
        defer { server.stop() }

        let connected = expectation(description: "client connected")
        let disconnected = expectation(description: "client revoked")
        server.onClientConnected = { connected.fulfill() }
        server.onClientDisconnected = { disconnected.fulfill() }
        try server.start()
        XCTAssertFalse(server.connectionReady)

        let client = try readyClient(port: port)
        defer { client.cancel() }
        client.send(
            content: handshakeRequest(token: token, name: "Revoked"),
            completion: .contentProcessed { _ in }
        )
        wait(for: [connected], timeout: 2)
        XCTAssertTrue(server.connectionReady)

        server.rotateAuthToken(Data(repeating: 0x34, count: 32))
        wait(for: [disconnected], timeout: 2)
        XCTAssertFalse(server.connectionReady)
    }

    func testReplacingConnectionIgnoresStaleCancellationCallback() throws {
        let port = testPort(offset: 5)
        let token = Data(repeating: 0x77, count: 32)
        let server = StreamingServer(
            port: port,
            mode: .wireless(authToken: token)
        )
        defer { server.stop() }

        let firstConnected = expectation(description: "first connected")
        let secondConnected = expectation(description: "second connected")
        var connectionCount = 0
        server.onClientConnected = {
            connectionCount += 1
            if connectionCount == 1 {
                firstConnected.fulfill()
            } else if connectionCount == 2 {
                secondConnected.fulfill()
            }
        }
        let disconnected = expectation(description: "new session disconnected")
        disconnected.isInverted = true
        server.onClientDisconnected = { disconnected.fulfill() }
        try server.start()

        let first = try readyClient(port: port)
        defer { first.cancel() }
        first.send(
            content: handshakeRequest(token: token, name: "First"),
            completion: .contentProcessed { _ in }
        )
        wait(for: [firstConnected], timeout: 2)

        let second = try readyClient(port: port)
        defer { second.cancel() }
        second.send(
            content: handshakeRequest(token: token, name: "Second"),
            completion: .contentProcessed { _ in }
        )
        wait(for: [secondConnected], timeout: 2)
        wait(for: [disconnected], timeout: 0.5)
    }

    func testBrightnessIsOptInAndOldSessionCannotChangeReplacement() throws {
        let port = testPort(offset: 7)
        let server = StreamingServer(port: port)
        defer { server.stop() }
        let saved = expectation(description: "tablet reported saved brightness")
        let replacement = expectation(description: "replacement reported its own brightness")
        server.onTabletBrightnessChanged = { generation, level in
            if level == 27 {
                server.setTabletBrightness(51, generation: generation)
                saved.fulfill()
            } else if level == 74 {
                server.setTabletBrightness(5, generation: generation - 1)
                server.setTabletBrightness(63, generation: generation)
                replacement.fulfill()
            }
        }
        try server.start()

        let oldClient = try readyClient(port: port)
        defer { oldClient.cancel() }
        XCTAssertEqual(try readBytes(13, from: oldClient).first, 1)

        // An old client gets only display configuration, not the new messages.
        let unexpected = expectation(description: "old client got a brightness message")
        unexpected.isInverted = true
        oldClient.receive(minimumIncompleteLength: 1, maximumLength: 1) { data, _, _, _ in
            if let data, !data.isEmpty { unexpected.fulfill() }
        }
        wait(for: [unexpected], timeout: 0.15)

        let first = try readyClient(port: port)
        defer { first.cancel() }
        first.send(content: Data([8, 13]), completion: .contentProcessed { _ in })
        XCTAssertEqual(try readBytes(14, from: first).last, 13)
        first.send(content: Data([14]), completion: .contentProcessed { _ in })
        first.send(content: Data([27]), completion: .contentProcessed { _ in })
        wait(for: [saved], timeout: 2)
        XCTAssertEqual(try readBytes(2, from: first), Data([14, 51]))

        let second = try readyClient(port: port)
        defer { second.cancel() }
        second.send(content: Data([8, 13]), completion: .contentProcessed { _ in })
        XCTAssertEqual(try readBytes(14, from: second).last, 13)
        second.send(content: Data([14, 74]), completion: .contentProcessed { _ in })
        wait(for: [replacement], timeout: 2)
        XCTAssertEqual(try readBytes(2, from: second), Data([14, 63]))
    }

    // Same bytes as TabletBrightnessTest on Android, including a permission revocation.
    func testWirelessBrightnessTracksActualLevelAndRevocation() throws {
        let port = testPort(offset: 8)
        let token = Data(repeating: 0, count: 32)
        let server = StreamingServer(port: port, mode: .wireless(authToken: token))
        defer { server.stop() }
        let revoked = expectation(description: "revocation hides the slider")
        var reported: [UInt8] = []
        var activeSession: UInt64?
        server.onTabletBrightnessChanged = { [weak server] generation, level in
            if let level {
                activeSession = generation
                reported.append(level)
                server?.setTabletBrightness(level == 27 ? 51 : 82, generation: generation)
            } else if generation == activeSession {
                XCTAssertEqual(reported, [27, 51])
                revoked.fulfill()
            }
        }
        try server.start()
        let client = try readyClient(port: port)
        defer { client.cancel() }
        client.send(content: handshakeRequest(token: token, name: "test"), completion: .contentProcessed { _ in })
        XCTAssertEqual(try readBytes(5, from: client), Data([83, 83, 87, 82, 0]))
        client.send(content: Data([8, 14, 77, 13]), completion: .contentProcessed { _ in })
        XCTAssertEqual(try readBytes(14, from: client).last, 13)
        client.send(content: Data([14, 101, 14, 27]), completion: .contentProcessed { _ in })
        XCTAssertEqual(try readBytes(2, from: client), Data([14, 51]))
        client.send(content: Data([14, 51]), completion: .contentProcessed { _ in })
        XCTAssertEqual(try readBytes(2, from: client), Data([14, 82]))
        client.send(content: Data([14, 0]), completion: .contentProcessed { _ in })
        wait(for: [revoked], timeout: 2)
    }

    func testBrightnessCoalescesSliderDragAndAllowsRetryAfterRejectedWrite() {
        var brightness = TabletBrightness()
        XCTAssertNil(brightness.request(50))
        XCTAssertNil(brightness.confirm(27))
        XCTAssertEqual(brightness.request(51), 51)
        XCTAssertNil(brightness.request(63))
        XCTAssertNil(brightness.request(82))
        XCTAssertEqual(brightness.confirm(51), 82)
        XCTAssertNil(brightness.confirm(51))
        XCTAssertEqual(brightness.request(82), 82)
        XCTAssertNil(brightness.request(51))
        XCTAssertEqual(brightness.confirm(82), 51)
    }

    private func readBytes(_ count: Int, from client: NWConnection) throws -> Data {
        let read = expectation(description: "received \(count) bytes")
        var received: Data?
        client.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, _ in
            received = data
            read.fulfill()
        }
        wait(for: [read], timeout: 2)
        return try XCTUnwrap(received)
    }

    private func readyClient(port: UInt16) throws -> NWConnection {
        let ready = expectation(description: "client ready")
        var failure: Error?
        let client = NWConnection(
            host: NWEndpoint.Host("127.0.0.1"),
            port: NWEndpoint.Port(rawValue: port)!,
            using: .tcp
        )
        client.stateUpdateHandler = { state in
            switch state {
            case .ready:
                ready.fulfill()
            case .failed(let error):
                failure = error
                ready.fulfill()
            default:
                break
            }
        }
        client.start(queue: queue)
        wait(for: [ready], timeout: 2)
        if let failure { throw failure }
        return client
    }

    private func handshakeRequest(token: Data, name: String) -> Data {
        let nameData = Data(name.utf8)
        var request = Data(HandshakeCodec.requestMagic)
        request.append(token)
        request.append(UInt8(nameData.count))
        request.append(nameData)
        return request
    }

    private func testPort(offset: UInt16) -> UInt16 {
        56_000 + UInt16(ProcessInfo.processInfo.processIdentifier % 500) + offset
    }
}
