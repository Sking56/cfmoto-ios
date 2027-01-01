import Foundation
import XCTest
@testable import OpenCFMotoCore

final class NegotiationTests: XCTestCase {
    struct Identity: ClientIdentityProvider {
        func reply(toHUID huid: String) throws -> Data { Data("{\"profile\":\"synthetic-no-crypto\"}".utf8) }
    }

    func testWakeRequiresBooleanRatherThanSubstringOrNumber() throws {
        XCTAssertTrue(try Negotiator.wakeAccepted(PXCFrame(command: 0x70000011, body: Data("{\"status\":true}".utf8))))
        XCTAssertFalse(try Negotiator.wakeAccepted(PXCFrame(command: 0x70000011, body: Data("{\"status\":false,\"other\":\"true\"}".utf8))))
        for value in ["1", "\"true\"", "null"] {
            XCTAssertThrowsError(try Negotiator.wakeAccepted(PXCFrame(command: 0x70000011, body: Data("{\"status\":\(value)}".utf8))))
        }
        XCTAssertThrowsError(try Negotiator.wakeAccepted(PXCFrame(command: 1)))
    }

    func testDashboardNotificationsAreReceiptOnlyOnEitherPXCChannel() throws {
        let client = Negotiator(dashboard: true)
        let commands: [UInt32] = [0x10020, 0x10040, 0x103a0, 0x103b0, 0x10430, 0x10450,
                                  0x10460, 0x10470, 0x104a0, 0x10690, 0x10750, 0x10780]
        for channel in [SessionChannel.pxcControl, .pxcData] {
            for command in commands {
                for body in [Data(), Data([0xff, 1, 0])] {
                    let result = try client.handle(.pxc(PXCFrame(command: command, body: body)), on: channel)
                    XCTAssertEqual(result.replies, [.pxc(PXCFrame(command: command + 1))])
                    XCTAssertTrue(result.evidence.isEmpty)
                    XCTAssertFalse(result.requestsKeyframe || result.requestsFrame)
                    XCTAssertNil(result.capture)
                }
                XCTAssertThrowsError(try client.handle(.pxc(PXCFrame(command: command + 1)), on: channel))
            }
            let ack = try client.handle(.pxc(PXCFrame(command: 0x201c1, body: Data([1]))), on: channel)
            XCTAssertTrue(ack.replies.isEmpty && ack.evidence.isEmpty)
            XCTAssertThrowsError(try client.handle(.pxc(PXCFrame(command: 0x103c0)), on: channel))
        }
    }

    func testDashboardClockEchoAndLocalFallback() throws {
        let client = Negotiator(dashboard: true)
        let header = Data(0..<16)
        let stamp = Data("2026-10-04 13:12:11.456000000".utf8)
        let valid = header + stamp + Data([1, 2])
        let frame = WireFrame.pxc(PXCFrame(command: 0x10600, body: valid))
        XCTAssertEqual(try client.handle(frame, on: .pxcData).replies, [.pxc(PXCFrame(command: 0x10601, body: valid))])
        XCTAssertThrowsError(try Negotiator().handle(frame, on: .pxcData))
        let date = Date(timeIntervalSince1970: 1_700_000_000.125)
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: -8 * 3600))
        let expected = Data("2023-11-14 14:13:20.125000000".utf8)
        let fallback = try DashboardClock.reply(to: Data(), now: date, zone: zone)
        XCTAssertEqual(fallback, Data([254,255,255,255, 0,0,0,0, 1,0,0,0, 0,0,0,0]) + expected)
        for field in [Data(repeating: 0, count: 29), Data(repeating: 32, count: 29),
                      Data("1970-01-01 00:00:00.000000000".utf8)] {
            let reply = try DashboardClock.reply(to: header + field + Data([5]), now: date, zone: zone)
            XCTAssertEqual(reply, header + expected + Data([5]))
        }
        XCTAssertThrowsError(try DashboardClock.reply(to: Data(count: 262_144)))
    }

    func testDashboardTreatsRequestedRateAsHintAndRepliesWithH264() throws {
        for (hint, expected): (Int32, Int32) in [(0, 30), (-1, 30), (15, 15), (60, 30), (30000, 30)] {
            var body = Data([32, 3, 130, 1])
            body.appendLittle(UInt32(bitPattern: hint))
            body.append(Data(count: 24))
            let frame = WireFrame.media(MediaFrame(command: 16, body: body))
            let result = try Negotiator(dashboard: true).handle(frame, on: .mediaControl)
            XCTAssertEqual(result.capture?.framesPerSecond, expected)
            XCTAssertEqual(result.replies, [.media(MediaFrame(command: 17, body: Data([2,0,0,0,32,3,128,1,0])))])
            if !(1...60).contains(hint) {
                XCTAssertThrowsError(try Negotiator().handle(frame, on: .mediaControl))
            }
        }
    }

    func testDashboardMediaVariantsKeepChannelAndEncoderChecks() throws {
        let client = Negotiator(dashboard: true)
        let dimensions = Data([32, 3, 144, 1, 30, 0, 0, 0])
        for suffix in [Data(), Data([2, 0, 0, 0])] {
            let request = MediaFrame(command: 16, body: dimensions + suffix)
            let result = try client.handle(.media(request), on: .mediaControl)
            XCTAssertEqual(result.capture?.height, 400)
            XCTAssertEqual(result.capture?.extensionFlag, 0)
            XCTAssertEqual(result.capture?.encoder, 2)
        }
        for suffix in [Data([2]), Data([3, 0, 0, 0])] {
            XCTAssertThrowsError(try client.handle(.media(MediaFrame(command: 16, body: dimensions + suffix)), on: .mediaControl))
        }
        for command: Int16 in [48, 64, 96, 128, 112, 114] {
            let frame = WireFrame.media(MediaFrame(command: command, body: Data([1, 2])))
            let data = command == 112 || command == 114
            let result = try client.handle(frame, on: data ? .mediaData : .mediaControl)
            XCTAssertEqual(result.requestsFrame, command == 114)
            XCTAssertEqual(result.requestsKeyframe, command == 112)
            let alternate = try client.handle(frame, on: data ? .mediaControl : .mediaData)
            XCTAssertEqual(alternate.replies, result.replies)
            XCTAssertEqual(alternate.requestsFrame, result.requestsFrame)
            XCTAssertEqual(alternate.requestsKeyframe, result.requestsKeyframe)
            XCTAssertThrowsError(try Negotiator().handle(.media(MediaFrame(command: command)),
                                                          on: data ? .mediaControl : .mediaData))
        }
    }

    func test450NKVoiceGrammarNotificationDoesNotEnableVoiceOrAdvanceHandshake() throws {
        let negotiator = Negotiator()
        for channel in [SessionChannel.pxcControl, .pxcData] {
            for body in [Data(), Data([0xff, 0, 0x42])] {
                let request = WireFrame.pxc(PXCFrame(command: 0x10470, body: body))
                let result = try negotiator.handle(request, on: channel)
                XCTAssertEqual(result.replies, [.pxc(PXCFrame(command: 0x10471))])
                XCTAssertTrue(result.evidence.isEmpty)
                XCTAssertNil(result.capture)
                XCTAssertFalse(result.requestsFrame || result.requestsKeyframe)
                XCTAssertThrowsError(try negotiator.handle(request, on: .mediaControl))
            }
            XCTAssertThrowsError(try negotiator.handle(.pxc(PXCFrame(command: 0x10471)), on: channel)) {
                XCTAssertEqual($0 as? ProtocolError, .unsupportedCommand)
            }
        }
    }

    func test450NKNotificationRepliesOnlyToObservedCommandWithoutAdvancingHandshake() throws {
        let negotiator = Negotiator()
        for body in [Data(), Data([0xff, 0, 0x41])] {
            let request = WireFrame.pxc(PXCFrame(command: 0x103b0, body: body))
            for channel in [SessionChannel.pxcControl, .pxcData] {
                let result = try negotiator.handle(request, on: channel)
                XCTAssertEqual(result.replies, [.pxc(PXCFrame(command: 0x103b1))])
                XCTAssertTrue(result.evidence.isEmpty)
                XCTAssertNil(result.capture)
                XCTAssertFalse(result.requestsKeyframe || result.requestsFrame)
            }
            XCTAssertThrowsError(try negotiator.handle(request, on: .mediaData))
        }
        for command: UInt32 in [0x103b1, 0x103c0] {
            XCTAssertThrowsError(try negotiator.handle(.pxc(PXCFrame(command: command)), on: .pxcControl)) {
                XCTAssertEqual($0 as? ProtocolError, .unsupportedCommand)
            }
        }
    }

    func testSpeedQueryAcceptsOpaqueRequestAndAlwaysRepliesEmpty() throws {
        let negotiator = Negotiator()
        for body in [Data(), Data([0x00, 0xff, 0x02]), Data("{}".utf8)] {
            let query = WireFrame.pxc(PXCFrame(command: 0x10690, body: body))
            let result = try negotiator.handle(query, on: .pxcControl)
            XCTAssertEqual(result.replies, [.pxc(PXCFrame(command: 0x10691))])
            XCTAssertTrue(result.evidence.isEmpty)
            XCTAssertFalse(result.requestsFrame)
            XCTAssertThrowsError(try negotiator.handle(query, on: .mediaControl))
        }
        let heartbeat = WireFrame.pxc(PXCFrame(command: 0x70000000, body: Data([1])))
        XCTAssertThrowsError(try negotiator.handle(heartbeat, on: .pxcControl))
    }

    func testKnownRepliesMatchIndependentFixturesAndTokenPolicy() throws {
        let negotiator = Negotiator(identity: Identity())
        let cases: [(String, String, SessionChannel)] = [
            ("handshake/car-ctrl-select.bin", "handshake/car-ctrl-ack.bin", .pxcControl),
            ("handshake/car-data-select.bin", "handshake/car-data-ack.bin", .pxcData),
            ("heartbeat/pxc-request.bin", "heartbeat/pxc-ack.bin", .pxcData),
            ("heartbeat/media-request.bin", "heartbeat/media-ack.bin", .mediaControl),
            ("capabilities/config-capture-request.bin", "capabilities/config-capture-reply.bin", .mediaControl),
            ("capabilities/version-request.bin", "capabilities/version-reply.bin", .mediaControl),
            ("capabilities/extend-request.bin", "capabilities/extend-reply.bin", .mediaControl),
            ("capabilities/start-h264-request.bin", "capabilities/start-h264-reply.bin", .mediaControl),
            ("video/data-start.bin", "video/data-start-ack.bin", .mediaData)
        ]
        for (request, reply, channel) in cases {
            var decoder = try StreamDecoder(format: request.contains("pxc") || request.contains("handshake") ? .pxc : .media)
            let frame = try XCTUnwrap(decoder.append(fixture(request)).first)
            let result = try negotiator.handle(frame, on: channel)
            XCTAssertEqual(result.replies.count, 1)
            XCTAssertEqual(try result.replies[0].encoded(), try fixture(reply))
        }
        let heartbeat = try negotiator.handle(.media(MediaFrame(command: 64, token: 123)), on: .mediaControl)
        XCTAssertEqual(heartbeat.replies, [.media(MediaFrame(command: 65, token: 0))])
    }

    func testSNUsesRequestIdentityAndNoGenericUnknownAcknowledgement() throws {
        var decoder = try StreamDecoder(format: .pxc)
        let frame = try XCTUnwrap(decoder.append(fixture("handshake/check-sn-request.bin")).first)
        let result = try Negotiator().handle(frame, on: .pxcControl)
        XCTAssertEqual(result.replies.count, 2)
        XCTAssertEqual(try result.replies[0].encoded(), try fixture("handshake/check-sn-ack.bin"))
        guard case .pxc(let reply) = result.replies[1] else { return XCTFail("Expected PXC") }
        let json = try JSONSerialization.jsonObject(with: reply.body) as? [String: Any]
        XCTAssertEqual(json?["id"] as? String, "SYNTHETIC-SN-0001")
        XCTAssertEqual(json?["isOk"] as? Bool, true)
        XCTAssertThrowsError(try Negotiator().handle(.pxc(PXCFrame(command: 0x33333)), on: .pxcControl))
        XCTAssertThrowsError(try Negotiator().handle(.pxc(PXCFrame(command: 0x10000)), on: .mediaControl))
    }

    func testClientInfoAcceptsLowercaseIdentityAndRejectsConflicts() throws {
        let client = Negotiator(identity: Identity(), dashboard: true)
        let lowercase = Data(#"{"huid":"fixture"}"#.utf8)
        let conflicting = Data(#"{"HUID":"other","huid":"fixture"}"#.utf8)
        let reply = try client.handle(.pxc(PXCFrame(command: 0x10010, body: lowercase)), on: .pxcControl)
        XCTAssertEqual(reply.evidence, [.identity])
        XCTAssertThrowsError(try client.handle(.pxc(PXCFrame(command: 0x10010, body: conflicting)), on: .pxcControl))
    }

    func testIdentityFailsExplicitlyWhenProviderMissing() throws {
        var decoder = try StreamDecoder(format: .pxc)
        let frame = try XCTUnwrap(decoder.append(fixture("capabilities/client-info-request.bin")).first)
        XCTAssertThrowsError(try Negotiator().handle(frame, on: .pxcControl)) { XCTAssertEqual($0 as? ProtocolError, .identityUnavailable) }
        XCTAssertEqual(try Negotiator(identity: Identity()).handle(frame, on: .pxcControl).evidence, [.identity])
    }

    func testCaptureValidationBeforeReplyAndPullDoesNotFabricateFrame() throws {
        var decoder = try StreamDecoder(format: .media)
        guard case .media(let request) = try XCTUnwrap(decoder.append(fixture("capabilities/config-capture-request.bin")).first) else {
            return XCTFail("Expected media")
        }
        let config = try CaptureConfiguration(body: request.body)
        XCTAssertEqual(config.width, 800); XCTAssertEqual(config.height, 384); XCTAssertEqual(config.framesPerSecond, 30)
        for length in 0..<30 { XCTAssertThrowsError(try CaptureConfiguration(body: Data(request.body.prefix(length)))) }
        for (offset, bytes) in [(0, [UInt8(0), 0]), (4, [0, 0, 0, 0]), (8, [3, 0, 0, 0])] {
            var invalid = request.body; invalid.replaceSubrange(offset..<(offset + bytes.count), with: bytes)
            XCTAssertThrowsError(try CaptureConfiguration(body: invalid)) { XCTAssertEqual($0 as? ProtocolError, .unsupportedCapture) }
        }
        let pull = try Negotiator().handle(.media(MediaFrame(command: 114)), on: .mediaData)
        XCTAssertTrue(pull.requestsFrame); XCTAssertEqual(pull.replies, [])
        XCTAssertThrowsError(try Negotiator().handle(.media(MediaFrame(command: 114)), on: .mediaControl))
    }

    func testReadinessNeedsEveryExchangeAndIgnoresOldGenerations() throws {
        var state = SessionStateMachine()
        let first = state.begin()
        XCTAssertThrowsError(try state.record(.pxcControl, generation: first))
        try state.acceptWake(generation: first)
        for item in HandshakeEvidence.allCases.dropLast().reversed() {
            try state.record(item, generation: first)
            XCTAssertEqual(state.state, .negotiating)
        }
        try state.record(.pxcControl, generation: first)
        try state.record(.h264, generation: first)
        XCTAssertEqual(state.state, .ready)
        state.stop(); state.stop()
        try state.record(.h264, generation: first)
        try state.acceptWake(generation: first)
        state.fail(.timeout, generation: first)
        XCTAssertEqual(state.state, .idle); XCTAssertTrue(state.evidence.isEmpty)
        let second = state.begin()
        try state.acceptWake(generation: second)
        state.fail(.connectionLost, generation: second)
        state.fail(.timeout, generation: second)
        XCTAssertEqual(state.state, .failed(.connectionLost))
        XCTAssertThrowsError(try state.record(.h264, generation: second))
    }
}
