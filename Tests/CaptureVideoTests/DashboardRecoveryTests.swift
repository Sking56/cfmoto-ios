import CoreMedia
import CoreVideo
import Foundation
import OpenCFMotoVideo
import VideoToolbox
import XCTest
@testable import CapturedVideo

// Used only on the serial dashboard pull caller.
private final class DashboardFixture {
    var now: TimeInterval = 0
    var builds = 0
    var closes = 0
    var failures: [Int: VideoError] = [:]
    var buildFailures: [Int: VideoError] = [:]
    var calls: [(UInt64, UInt64, Bool)] = []
    var nonKeyframe = false
    var stopDuringEncode: DashboardFrames?

    func make() throws -> any CapturedVideoEncoding {
        builds += 1
        if let error = buildFailures[builds] { throw error }
        return Encoder(self)
    }

    private final class Encoder: CapturedVideoEncoding {
        let fixture: DashboardFixture
        init(_ fixture: DashboardFixture) { self.fixture = fixture }
        func encode(_ buffer: CVPixelBuffer, sequence: UInt64, generation: UInt64, forceKeyframe: Bool,
                    presentationTime: CMTime?) throws -> EncodedAccessUnit {
            fixture.calls.append((sequence, generation, forceKeyframe))
            fixture.stopDuringEncode?.stop()
            if let error = fixture.failures[fixture.calls.count] { throw error }
            return EncodedAccessUnit(bytes: Data([1]), isKeyframe: forceKeyframe && !fixture.nonKeyframe,
                                     sequence: sequence, generation: generation)
        }
        func close() { fixture.closes += 1 }
    }
}

final class DashboardRecoveryTests: XCTestCase {
    private func setup() throws -> (DashboardFrames, DashboardFixture, DashboardVideoEncoder) {
        let frames = DashboardFrames(), fixture = DashboardFixture()
        let encoder = try DashboardVideoEncoder(frames: frames, width: 800, height: 400, fps: 30,
            uptime: { fixture.now }, makeEncoder: { _ in try fixture.make() })
        let source = try SyntheticFrameSource(width: 800, height: 400)
        frames.offer(try source.frame(sequence: 0), time: .zero, layout: CaptureImageLayout())
        return (frames, fixture, encoder)
    }

    func testTransitionRetriesSameSequenceWithFreshKeyframe() throws {
        let (_, fixture, encoder) = try setup()
        defer { encoder.close() }
        _ = try XCTUnwrap(encoder.pull(sequence: 10, generation: 1, keyframe: false))
        fixture.failures[2] = .frameworkOperationFailure(.submit, kVTVideoEncoderNotAvailableNowErr)
        let unit = try XCTUnwrap(encoder.pull(sequence: 11, generation: 2, keyframe: false))
        XCTAssertTrue(unit.isKeyframe)
        XCTAssertEqual(unit.sequence, 11); XCTAssertEqual(unit.generation, 2)
        XCTAssertEqual(fixture.calls.map { $0.0 }, [10, 11, 11])
        XCTAssertEqual(fixture.calls.map { $0.1 }, [1, 2, 2])
        XCTAssertEqual(fixture.calls.map { $0.2 }, [true, true, true])
        XCTAssertEqual(encoder.resetCount, 1); XCTAssertEqual(fixture.builds, 2)
    }

    func testTransientConstructionAndBoundedRetry() throws {
        let (_, fixture, encoder) = try setup()
        defer { encoder.close() }
        fixture.buildFailures[1] = .frameworkOperationFailure(.create, kVTVideoEncoderNotAvailableNowErr)
        fixture.failures[1] = .frameworkOperationFailure(.callback, kVTInvalidSessionErr)
        XCTAssertThrowsError(try encoder.pull(sequence: 0, generation: 1, keyframe: true)) {
            XCTAssertEqual($0 as? VideoError, .frameworkOperationFailure(.callback, kVTInvalidSessionErr))
        }
        XCTAssertEqual(fixture.builds, 2); XCTAssertEqual(encoder.resetCount, 1)
    }

    func testRollingLimitAndExpiry() throws {
        let (_, fixture, encoder) = try setup()
        defer { encoder.close() }
        for index in 1...4 {
            fixture.failures[fixture.calls.count + 1] = .frameworkOperationFailure(.completeFrames, kVTInvalidSessionErr)
            if index < 4 {
                XCTAssertTrue(try XCTUnwrap(encoder.pull(sequence: UInt64(index), generation: 1, keyframe: false)).isKeyframe)
            } else {
                XCTAssertThrowsError(try encoder.pull(sequence: 4, generation: 1, keyframe: false))
            }
        }
        XCTAssertEqual(encoder.resetCount, 3)
    }

    func testWindowExpires() throws {
        let (_, fixture, encoder) = try setup()
        defer { encoder.close() }
        for index in 0..<4 {
            fixture.now = Double(index) * 10
            fixture.failures[fixture.calls.count + 1] = .frameworkOperationFailure(.callback, kVTVideoEncoderMalfunctionErr)
            XCTAssertTrue(try XCTUnwrap(encoder.pull(sequence: UInt64(index), generation: 1, keyframe: false)).isKeyframe)
        }
        XCTAssertEqual(encoder.resetCount, 4)
    }

    func testUnrelatedErrorsAndMissingIDRAreTerminal() throws {
        let errors: [VideoError] = [.frameworkOperationFailure(.property, kVTInvalidSessionErr),
            .frameworkOperationFailure(.sampleCopy, kVTVideoEncoderNotAvailableNowErr),
            .frameworkOperationFailure(.submit, -50), .invalidNAL, .missingOutput]
        for error in errors {
            let (_, fixture, encoder) = try setup()
            fixture.failures[1] = error
            XCTAssertThrowsError(try encoder.pull(sequence: 0, generation: 1, keyframe: true)) {
                XCTAssertEqual($0 as? VideoError, error)
            }
            XCTAssertEqual(encoder.resetCount, 0); XCTAssertEqual(fixture.builds, 1)
            encoder.close()
        }
        let (_, fixture, encoder) = try setup()
        defer { encoder.close() }
        fixture.nonKeyframe = true
        XCTAssertThrowsError(try encoder.pull(sequence: 0, generation: 1, keyframe: true)) {
            XCTAssertEqual($0 as? VideoError, .invalidNAL)
        }
    }

    func testDroppedFrameRestartsSameGenerationWithIDRThenResumes() throws {
        let (_, fixture, encoder) = try setup()
        defer { encoder.close() }
        _ = try XCTUnwrap(encoder.pull(sequence: 0, generation: 1, keyframe: true))
        fixture.failures[2] = .frameDropped
        XCTAssertTrue(try XCTUnwrap(encoder.pull(sequence: 1, generation: 1, keyframe: false)).isKeyframe)
        XCTAssertFalse(try XCTUnwrap(encoder.pull(sequence: 2, generation: 1, keyframe: false)).isKeyframe)
        XCTAssertEqual(fixture.calls.map { $0.0 }, [0, 1, 1, 2])
        XCTAssertEqual(fixture.calls.map { $0.2 }, [true, false, true, false])
        XCTAssertEqual(encoder.resetCount, 1)
    }

    func testPersistentDropIsTerminalAfterOneReplacement() throws {
        let (_, fixture, encoder) = try setup()
        defer { encoder.close() }
        fixture.failures[1] = .frameDropped
        fixture.failures[2] = .frameDropped
        XCTAssertThrowsError(try encoder.pull(sequence: 0, generation: 1, keyframe: true)) {
            XCTAssertEqual($0 as? VideoError, .frameDropped)
        }
        XCTAssertEqual(fixture.calls.map { $0.0 }, [0, 0])
        XCTAssertEqual(fixture.calls.map { $0.2 }, [true, true])
        XCTAssertEqual(fixture.builds, 2)
        XCTAssertEqual(encoder.resetCount, 1)
    }

    func testStopSuppressesOutputAndRecovery() throws {
        for failure in [false, true] {
            let (frames, fixture, encoder) = try setup()
            fixture.stopDuringEncode = frames
            if failure { fixture.failures[1] = .frameworkOperationFailure(.submit, kVTInvalidSessionErr) }
            XCTAssertNil(try encoder.pull(sequence: 0, generation: 1, keyframe: true))
            XCTAssertNil(try encoder.pull(sequence: 0, generation: 1, keyframe: true))
            XCTAssertEqual(encoder.resetCount, 0); XCTAssertEqual(fixture.builds, 1)
            encoder.close()
        }
    }
}
