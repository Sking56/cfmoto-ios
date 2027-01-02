import Foundation
import Network
import OpenCFMotoCore
import XCTest
@testable import EasyConnectTransport

private final class HeldWrites: @unchecked Sendable {
    var completions: [@Sendable (NWError?) -> Void] = []
    var bytes: [Data] = []
    var snapshots: [EasyConnectTestSnapshot] = []
    func send(_ bytes: Data, completion: @escaping @Sendable (NWError?) -> Void) {
        self.bytes.append(bytes); completions.append(completion)
    }
}

final class EasyConnectTransportTests: XCTestCase {
    func testWriteGapExcludesStartupAndKeepsLongestInterval() {
        var snapshot = EasyConnectTestSnapshot()
        snapshot.recordVideoWrite(at: 100)
        XCTAssertNil(snapshot.longestVideoWriteGap)
        snapshot.recordVideoWrite(at: 100.125)
        snapshot.recordVideoWrite(at: 105.375)
        snapshot.recordVideoWrite(at: 105.5)
        XCTAssertEqual(snapshot.firstVideoWriteUptime, 100)
        XCTAssertEqual(snapshot.longestVideoWriteGap, 5.25)
    }

    func testContinuityPinsPeerAndDoesNotRenewDuration() throws {
        let recovery = MirrorContinuity()
        XCTAssertTrue(recovery.accept(try XCTUnwrap(IPv4Address("192.168.50.2"))))
        XCTAssertFalse(recovery.accept(try XCTUnwrap(IPv4Address("192.168.50.3"))))
        XCTAssertTrue(recovery.accept(try XCTUnwrap(IPv4Address("192.168.50.2"))))
        let first = DispatchTime.now() + 60
        XCTAssertEqual(recovery.establish(first), first)
        XCTAssertEqual(recovery.establish(first + 30), first)
    }

    func testDeadlineDistinguishesHandshakeFromMissingVideoRequests() {
        var progress = EasyConnectTestSnapshot()
        XCTAssertEqual(progress.waitingFor, "Callback listeners")
        progress.listenersReady = 3
        progress.wakeProgress = "Opening TCP"
        XCTAssertEqual(progress.waitingFor, "Opening TCP")
        progress.wakeAccepted = true
        XCTAssertEqual(progress.waitingFor, "Dashboard handshake")
        progress.handshakeSteps = progress.handshakeTotal
        XCTAssertEqual(progress.waitingFor, "Video start")
        progress.startChannel = "Media control"
        XCTAssertEqual(progress.waitingFor, "First frame request")
        progress.pullChannel = "Media data"
        XCTAssertEqual(progress.waitingFor, "First frame")
        progress.frames = 1
        XCTAssertEqual(progress.waitingFor, "Stream completion")
    }

    @MainActor
    func testModelRetainsOwnershipUntilStoppedWorkerSettles() async throws {
        let gate = DispatchSemaphore(value: 0)
        var creates = 0
        let model = EasyConnectPatternModel { configuration, updated in
            creates += 1
            let session = EasyConnectTestSession(configuration: configuration, updated: updated)
            session.queue.async { _ = gate.wait(timeout: .now() + 5) }
            return session
        }
        model.host = "192.168.1.2"
        model.start()
        XCTAssertTrue(model.running)
        model.stop()
        XCTAssertTrue(model.running)
        XCTAssertFalse(model.canStop)
        XCTAssertEqual(model.snapshot.phase, .stopping)
        model.start()
        XCTAssertEqual(creates, 1)
        gate.signal()
        for _ in 0..<100 where model.running { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(model.running)
        XCTAssertEqual(model.snapshot.phase, .stopped)
        XCTAssertEqual(model.snapshot.frames, 0)
    }

    func testExplicitAddressAndPortValidation() throws {
        for host in ["10.1.2.3", "172.16.2.3", "172.31.2.3", "192.168.1.2"] {
            XCTAssertEqual(try EasyConnectTestConfiguration(host: host).host, host)
        }
        for host in ["", "localhost", "example.com", "127.0.0.1", "8.8.8.8", "169.254.1.2", "::1",
                     "172.32.1.2", "192.168.1.0", "192.168.1.255", "010.1.2.3", "10.1.2.3 "] {
            XCTAssertThrowsError(try EasyConnectTestConfiguration(host: host))
        }
        for ports: [UInt16] in [[], [1, 2, 3], [0, 2, 3, 4], [1, 1, 3, 4]] {
            XCTAssertThrowsError(try EasyConnectTestConfiguration(host: "10.1.2.3", ports: ports))
        }
        XCTAssertNoThrow(try EasyConnectTestConfiguration(host: "127.0.0.1", scope: .loopback))
        XCTAssertThrowsError(try EasyConnectTestConfiguration(host: "10.1.2.3", scope: .loopback))
    }

    func testFailureRetainsStageChannelAndIncompleteStepsAfterCleanup() throws {
        let session = try makeSession()
        let peer = try EasyConnectPeer(NWConnection(host: .ipv4(.loopback), port: 10921, using: .tcp),
                                       format: .media, channel: .mediaControl)
        try session.queue.sync {
            let generation = session.state.begin()
            try session.state.acceptWake(generation: generation)
            try session.state.record(.mediaControl, generation: generation)
            session.snapshot.phase = .negotiating
            session.fail(ProtocolError.unsupportedCommand, peer: peer)
            session.finish(.connectionLost)
            XCTAssertEqual(session.snapshot.phase, .failed)
            XCTAssertEqual(session.snapshot.failedDuring, .negotiating)
            XCTAssertEqual(session.snapshot.detail, "Media control · unsupportedCommand")
            XCTAssertEqual(session.snapshot.handshakeSteps, 1)
            XCTAssertEqual(session.snapshot.missingSteps.count, 8)
            XCTAssertFalse(session.snapshot.missingSteps.contains("mediaControl"))
        }
    }

    func testBonjourWakePinsOnlyPrivateResolvedPeer() throws {
        let service = NWEndpoint.service(name: "Fixture", type: "_EasyConn._tcp", domain: "local.", interface: nil)
        let config = try EasyConnectTestConfiguration(dashboardService: service)
        let session = EasyConnectTestSession(configuration: config, updated: { _ in })
        let peer = NWEndpoint.hostPort(host: "192.168.50.2", port: 34123)
        XCTAssertFalse(session.accepts(peer))
        XCTAssertThrowsError(try session.pinDashboardPeer(nil))
        XCTAssertThrowsError(try session.pinDashboardPeer(.hostPort(host: "8.8.8.8", port: 1234)))
        try session.pinDashboardPeer(peer)
        XCTAssertTrue(session.accepts(.hostPort(host: "192.168.50.2", port: 5555)))
        XCTAssertThrowsError(try session.pinDashboardPeer(.hostPort(host: "192.168.50.3", port: 1234)))
        XCTAssertFalse(session.accepts(.hostPort(host: "192.168.50.3", port: 1234)))
        XCTAssertThrowsError(try EasyConnectTestConfiguration(dashboardService: peer))
    }

    func testCallbacksRequireExactConfiguredIPv4Peer() throws {
        let session = try makeSession()
        XCTAssertTrue(session.accepts(.hostPort(host: .ipv4(.loopback), port: 1234)))
        XCTAssertFalse(session.accepts(.hostPort(host: .ipv4(IPv4Address("127.0.0.2")!), port: 1234)))
        XCTAssertFalse(session.accepts(.hostPort(host: .name("localhost", nil), port: 1234)))
        XCTAssertFalse(session.accepts(.hostPort(host: .ipv6(.loopback), port: 1234)))
    }

    private func makeSession(_ writes: HeldWrites = HeldWrites()) throws -> EasyConnectTestSession {
        try EasyConnectTestSession(configuration: EasyConnectTestConfiguration(host: "127.0.0.1", scope: .loopback),
                                  updated: { _ in }, sendOperation: { _, bytes, completion in writes.send(bytes, completion: completion) })
    }

    private func ready(_ session: EasyConnectTestSession, _ channel: SessionChannel = .mediaData) throws -> EasyConnectPeer {
        let peer = try EasyConnectPeer(NWConnection(host: .ipv4(.loopback), port: 10920, using: .tcp),
                                          format: channel == .mediaData || channel == .mediaControl ? .media : .pxc, channel: channel)
        try session.queue.sync {
            let generation = session.state.begin()
            try session.state.acceptWake(generation: generation)
            for evidence in HandshakeEvidence.allCases { try session.state.record(evidence, generation: generation) }
            session.peers.append(peer)
            session.capture = try capture()
        }
        return peer
    }

    private func capture() throws -> CaptureConfiguration {
        var bytes = Data([0x20, 3, 0x80, 1, 30, 0, 0, 0, 2, 0, 0, 0])
        bytes.append(Data(repeating: 0, count: 18))
        return try CaptureConfiguration(body: bytes)
    }

    private func complete(_ writes: HeldWrites, _ session: EasyConnectTestSession, error: NWError? = nil) {
        session.queue.sync { writes.completions.removeFirst()(error) }
        session.queue.sync {}
    }

    func testStopBeforeStartIsTerminalAndIdempotent() throws {
        let terminal = expectation(description: "stopped")
        terminal.assertForOverFulfill = true
        let session = try EasyConnectTestSession(
            configuration: EasyConnectTestConfiguration(host: "127.0.0.1", scope: .loopback), updated: { snapshot in
                XCTAssertEqual(snapshot.phase, .stopped); XCTAssertEqual(snapshot.frames, 0); terminal.fulfill()
            })
        session.stop(); session.start(); session.stop()
        wait(for: [terminal], timeout: 2)
        session.queue.sync { XCTAssertTrue(session.peers.isEmpty) }
    }

    func testDashboardPublishesFirstSuccessfulVideoWriteWithoutAnotherPull() throws {
        let writes = HeldWrites()
        let queued = XCTestExpectation(description: "First video frame queued")
        let session = try EasyConnectTestSession(
            configuration: EasyConnectTestConfiguration(host: "127.0.0.1", scope: .loopback, profile: .dashboard),
            updated: {
                if $0.frames == 1 && $0.sentFrames == 0 && !writes.snapshots.contains(where: { $0.frames == 1 && $0.sentFrames == 0 }) {
                    queued.fulfill()
                }
                writes.snapshots.append($0)
            },
            sendOperation: { _, bytes, completion in writes.send(bytes, completion: completion) })
        defer { session.stop() }
        let peer = try ready(session, .mediaControl)
        try session.queue.sync {
            session.snapshot.wakeAccepted = true
            try session.handle(.media(MediaFrame(command: 112)), from: peer)
            try session.handle(.media(MediaFrame(command: 114)), from: peer)
        }
        guard XCTWaiter.wait(for: [queued], timeout: 3) == .completed else {
            return XCTFail("First video frame was not queued")
        }
        session.queue.sync {
            XCTAssertEqual(session.snapshot.frames, 1)
            XCTAssertEqual(session.snapshot.sentFrames, 0)
            XCTAssertFalse(writes.snapshots.contains { $0.sentFrames > 0 })
        }
        guard session.queue.sync(execute: { !writes.completions.isEmpty }) else {
            return XCTFail("Missing start acknowledgement")
        }
        complete(writes, session) // Start acknowledgement
        session.queue.sync {
            XCTAssertEqual(session.snapshot.sentFrames, 0)
            XCTAssertFalse(writes.snapshots.contains { $0.sentFrames > 0 })
            XCTAssertEqual(writes.completions.count, 1)
        }
        guard session.queue.sync(execute: { !writes.completions.isEmpty }) else {
            return XCTFail("Missing video write")
        }
        complete(writes, session) // Video
        session.queue.sync {
            XCTAssertEqual(writes.snapshots.last?.phase, .streaming)
            XCTAssertEqual(writes.snapshots.last?.sentFrames, 1)
            XCTAssertNotNil(writes.snapshots.last?.firstVideoWriteUptime)
            XCTAssertEqual(writes.snapshots.last?.sentVideoBytes, session.snapshot.sentVideoBytes)
            XCTAssertGreaterThan(session.snapshot.sentVideoBytes, 0)
        }
    }

    func testDashboardRepeatedStartDuringHeldReplyAndScheduledPull() throws {
        let writes = HeldWrites()
        let session = try EasyConnectTestSession(
            configuration: EasyConnectTestConfiguration(host: "127.0.0.1", scope: .loopback, profile: .dashboard),
            updated: { _ in }, sendOperation: { _, bytes, completion in writes.send(bytes, completion: completion) })
        defer { session.stop() }
        let control = try ready(session, .mediaControl)
        let start = WireFrame.media(MediaFrame(command: 112))
        let pull = WireFrame.media(MediaFrame(command: 114))
        let ack = try MediaFrame(command: 113).encoded()
        try session.queue.sync {
            session.snapshot.wakeAccepted = true
            try session.handle(start, from: control)
            try session.handle(start, from: control)
            XCTAssertEqual(session.snapshot.frames, 0)
            XCTAssertEqual(session.snapshot.mediaStarts, 2)
            XCTAssertEqual(writes.bytes, [ack])
        }
        complete(writes, session)
        complete(writes, session)
        try session.queue.sync {
            try session.handle(pull, from: control)
            try session.handle(start, from: control)
            try session.handle(pull, from: control)
        }
        let limit = Date().addingTimeInterval(3)
        while session.queue.sync(execute: { session.snapshot.frames < 2 }), Date() < limit {
            Thread.sleep(forTimeInterval: 0.01)
        }
        try session.queue.sync {
            XCTAssertEqual(session.snapshot.frames, 2)
            XCTAssertEqual(session.snapshot.keyframes, 2)
            XCTAssertEqual(control.writer.pendingWriteCount, 3)
            XCTAssertEqual(writes.bytes.count, 3)
            XCTAssertNotEqual(writes.bytes.last, ack)
            try session.handle(start, from: control)
        }
        for _ in 0..<4 {
            guard session.queue.sync(execute: { !writes.completions.isEmpty }) else {
                return XCTFail("Missing ordered video or start response")
            }
            complete(writes, session)
        }
        session.queue.sync {
            guard writes.bytes.count == 6 else { return XCTFail("Unexpected response count") }
            XCTAssertEqual(writes.bytes[3], ack)
            XCTAssertNotEqual(writes.bytes[4], ack)
            XCTAssertEqual(writes.bytes.last, ack)
            XCTAssertEqual(session.snapshot.sentFrames, 2)
            XCTAssertNotNil(session.snapshot.longestVideoWriteGap)
        }
    }

    func testDashboardStartRequiresAcceptedWakeAndAllFivePatternSteps() throws {
        let required: [HandshakeEvidence] = [.pxcControl, .pxcData, .identity, .mediaControl, .captureConfiguration]
        for skip in 0...required.count {
            let session = try EasyConnectTestSession(
                configuration: EasyConnectTestConfiguration(host: "127.0.0.1", scope: .loopback, profile: .dashboard),
                updated: { _ in })
            let peer = try EasyConnectPeer(NWConnection(host: .ipv4(.loopback), port: 10921, using: .tcp),
                                          format: .media, channel: .mediaControl)
            try session.queue.sync {
                let generation = session.state.begin()
                try session.state.acceptWake(generation: generation)
                session.snapshot.wakeAccepted = skip != required.count
                for (index, step) in required.enumerated() where index != skip {
                    try session.state.record(step, generation: generation)
                }
                session.capture = try capture()
                let start = WireFrame.media(MediaFrame(command: 112))
                XCTAssertThrowsError(try session.handle(start, from: peer)) {
                    XCTAssertEqual($0 as? SessionTransitionError, .invalidTransition)
                }
                XCTAssertEqual(peer.writer.pendingWriteCount, 0)
                XCTAssertEqual(session.snapshot.frames, 0)
            }
        }
    }

    func testStartAndPullRequireFullHandshake() throws {
        let session = try makeSession()
        let peer = try EasyConnectPeer(NWConnection(host: .ipv4(.loopback), port: 10920, using: .tcp),
                                      format: .media, channel: .mediaData)
        try session.queue.sync {
            session.state.begin()
            for command: Int16 in [112, 114] {
                XCTAssertThrowsError(try session.handle(.media(MediaFrame(command: command)), from: peer))
            }
            XCTAssertEqual(session.snapshot.frames, 0)
            XCTAssertEqual(peer.writer.pendingWriteCount, 0)
        }
    }

    func testPullCannotEmitBeforeDataStart() throws {
        let session = try makeSession()
        let peer = try ready(session)
        try session.queue.sync {
            XCTAssertThrowsError(try session.handle(.media(MediaFrame(command: 114)), from: peer))
            XCTAssertEqual(session.snapshot.frames, 0)
        }
    }

    func testBatchedPullsWaitForEveryHeldWriteBeforeCompletion() throws {
        let writes = HeldWrites()
        let session = try makeSession(writes)
        let peer = try ready(session)
        try session.queue.sync {
            try session.handle(.media(MediaFrame(command: 112)), from: peer)
            session.snapshot.frames = 9
            for _ in 0..<3 { try session.handle(.media(MediaFrame(command: 114)), from: peer) }
            XCTAssertEqual(peer.writer.pendingWriteCount, 4)
            XCTAssertEqual(session.snapshot.sentFrames, 0)
            XCTAssertEqual(session.snapshot.peakQueueDepth, 4)
            XCTAssertEqual(writes.bytes, [try MediaFrame(command: 113).encoded()])
            session.finishIfDrained()
            XCTAssertEqual(session.snapshot.phase, .streaming)
        }
        for _ in 0..<3 {
            complete(writes, session)
            session.queue.sync { XCTAssertEqual(session.snapshot.phase, .streaming) }
        }
        complete(writes, session)
        session.queue.sync {
            XCTAssertEqual(session.snapshot.phase, .completed)
            XCTAssertEqual(session.snapshot.frames, 12)
            XCTAssertEqual(session.snapshot.sentFrames, 3)
            XCTAssertEqual(session.snapshot.sentVideoBytes, writes.bytes.dropFirst().reduce(0) { $0 + $1.count - 4 })
            XCTAssertEqual(session.snapshot.queueDepth, 0)
            XCTAssertEqual(peer.writer.pendingWriteCount, 0)
        }
    }

    func testStopRejectsLatePullAndHeldCompletion() throws {
        let writes = HeldWrites()
        let session = try makeSession(writes)
        let peer = try ready(session)
        try session.queue.sync { try session.handle(.media(MediaFrame(command: 112)), from: peer) }
        complete(writes, session)
        try session.queue.sync { try session.handle(.media(MediaFrame(command: 114)), from: peer) }
        session.stop()
        session.queue.sync {}
        complete(writes, session)
        try session.queue.sync {
            try session.handle(.media(MediaFrame(command: 114)), from: peer)
            XCTAssertEqual(session.snapshot.phase, .stopped)
            XCTAssertEqual(session.snapshot.frames, 1)
            XCTAssertEqual(writes.bytes.count, 2)
            XCTAssertEqual(peer.writer.pendingWriteCount, 0)
        }
    }

    func testWriteFailureNeverReportsCompletion() throws {
        let writes = HeldWrites()
        let session = try makeSession(writes)
        let peer = try ready(session)
        try session.queue.sync { try session.handle(.media(MediaFrame(command: 112)), from: peer) }
        complete(writes, session, error: .posix(.ECONNRESET))
        session.queue.sync {
            XCTAssertEqual(session.snapshot.phase, .failed)
            XCTAssertEqual(session.snapshot.failure, .sendFailed)
            XCTAssertEqual(peer.writer.pendingWriteCount, 0)
        }
    }

    func testHeldWritesRetainBoundedCapacity() throws {
        let writes = HeldWrites()
        let session = try makeSession(writes)
        let peer = try ready(session)
        try session.queue.sync {
            try session.handle(.media(MediaFrame(command: 112)), from: peer)
            for _ in 0..<3 { try session.handle(.media(MediaFrame(command: 114)), from: peer) }
            XCTAssertThrowsError(try session.handle(.media(MediaFrame(command: 114)), from: peer)) {
                XCTAssertEqual($0 as? WriteQueueError, .capacityExceeded)
            }
            XCTAssertEqual(session.snapshot.frames, 3)
            XCTAssertEqual(peer.writer.pendingWriteCount, 4)
            session.finish(.writeQueueFull)
        }
    }

    func testRejectedMedia16PreservesNumericRequestAndDoesNotReply() throws {
        let session = try makeSession()
        let control = try EasyConnectPeer(NWConnection(host: .ipv4(.loopback), port: 10921, using: .tcp),
                                         format: .media, channel: .mediaControl)
        session.queue.sync {
            var body = Data([32, 3, 130, 1, 30, 0, 0, 0, 3, 0, 0, 0, 5, 0, 0, 0])
            body.append(Data(count: 16))
            body.append(Data("fixture-only".utf8))
            do {
                try session.handle(.media(MediaFrame(command: 16, body: body)), from: control)
                XCTFail("Unsupported encoder accepted")
            } catch { session.fail(error, peer: control) }
            let result = session.snapshot
            XCTAssertEqual(result.failure, .unsupportedCapture)
            XCTAssertEqual(result.captureRequest?.width, 800)
            XCTAssertEqual(result.captureRequest?.height, 386)
            XCTAssertEqual(result.captureRequest?.fps, 30)
            XCTAssertEqual(result.captureRequest?.encoder, 3)
            XCTAssertEqual(result.captureRequest?.codecSupport, 5)
            XCTAssertEqual(result.captureRequest?.byteCount, body.count)
            XCTAssertFalse(String(describing: result).contains("fixture-only"))
            XCTAssertEqual(result.format, "—")
            XCTAssertEqual(control.writer.pendingWriteCount, 0)
        }
    }

    func testUnsupportedGeometryAndDuplicateSelectorFailClosed() throws {
        let session = try makeSession()
        let control = try EasyConnectPeer(NWConnection(host: .ipv4(.loopback), port: 10921, using: .tcp),
                                         format: .media, channel: .mediaControl)
        try session.queue.sync {
            var body = Data([0x40, 6, 0, 3, 30, 0, 0, 0, 2, 0, 0, 0])
            body.append(Data(repeating: 0, count: 18))
            XCTAssertThrowsError(try session.handle(.media(MediaFrame(command: 16, body: body)), from: control)) {
                XCTAssertEqual($0 as? EasyConnectTestError, .unsupportedCapture)
            }
        }
        let peer = try ready(session, .pxcControl)
        try session.queue.sync { XCTAssertThrowsError(try session.handle(.pxc(PXCFrame(command: 0x10000)), from: peer)) }
    }
}
