import CaptureReceiver
import CoreMedia
import CoreVideo
import Foundation
import OpenCFMotoVideo
import XCTest
import VideoToolbox
@testable import CapturedVideo

// Configuration is set before work starts; tests inspect counters after worker/settlement synchronization.
private final class RecoveryFixture: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var builds = 0
    private(set) var submissions: [(UInt64, CMTime, Bool)] = []
    let failures: [Int: VideoError]
    var failingBuild: Int?
    var heldBuild: Int?
    var heldSubmission: Int?
    var nonKeyframeSubmission: Int?
    let held = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)

    init(failures: [Int: VideoError]) { self.failures = failures }

    func make(_ format: OSType) throws -> any CapturedVideoEncoding {
        lock.lock(); builds += 1; let number = builds; lock.unlock()
        if heldBuild == number { held.signal(); _ = release.wait(timeout: .now() + 5) }
        if failingBuild == number { throw VideoError.frameworkOperationFailure(.create, kVTInvalidSessionErr) }
        return try FixtureEncoder(fixture: self, format: format)
    }

    func submitted(_ sequence: UInt64, time: CMTime, keyframe: Bool) throws -> Bool {
        lock.lock(); submissions.append((sequence, time, keyframe)); let number = submissions.count; lock.unlock()
        if heldSubmission == number { held.signal(); _ = release.wait(timeout: .now() + 5) }
        if let failure = failures[number] { throw failure }
        return number == nonKeyframeSubmission
    }

    private final class FixtureEncoder: CapturedVideoEncoding {
        let fixture: RecoveryFixture
        let native: H264Encoder
        init(fixture: RecoveryFixture, format: OSType) throws {
            self.fixture = fixture
            native = try H264Encoder(width: 800, height: 384, framesPerSecond: 30, pixelFormat: format)
        }
        func encode(_ buffer: CVPixelBuffer, sequence: UInt64, generation: UInt64, forceKeyframe: Bool,
                    presentationTime: CMTime?) throws -> EncodedAccessUnit {
            if try fixture.submitted(sequence, time: presentationTime!, keyframe: forceKeyframe) {
                return EncodedAccessUnit(bytes: Data([0, 0, 0, 1, 0x41]), isKeyframe: false, sequence: sequence, generation: generation)
            }
            return try native.encode(buffer, sequence: sequence, generation: generation,
                                     forceKeyframe: forceKeyframe, presentationTime: presentationTime)
        }
        func close() { native.close() }
    }
}

final class CaptureVideoTests: XCTestCase {
    private let suffix = "/" + String(repeating: "ab", count: 32) + "/" + String(repeating: "cd", count: 16)

    func testReceiverCodeRestrictsEndpointAndCredentialShape() throws {
        for host in ["10.0.0.1", "172.16.0.1", "172.31.255.1", "192.168.1.2"] {
            let configuration = try ReceiverConfiguration(code: "cfmoto-capture-v1://\(host):1234" + suffix)
            XCTAssertEqual(configuration.host, host); XCTAssertEqual(configuration.port, 1234)
            XCTAssertEqual(configuration.certificatePin.count, 32); XCTAssertEqual(configuration.token.count, 16)
        }
        let invalid = ["127.0.0.1", "localhost", "8.8.8.8", "0.0.0.0", "169.254.1.1", "224.1.1.1", "172.32.0.1", "192.168.1.255", "192.168.1.0", "::1"]
        for host in invalid { XCTAssertThrowsError(try ReceiverConfiguration(code: "cfmoto-capture-v1://\(host):1234" + suffix)) }
        for code in ["http://10.0.0.1:1234" + suffix, "cfmoto-capture-v1://10.0.0.1:0" + suffix,
                     "cfmoto-capture-v1://user@10.0.0.1:1234" + suffix, "cfmoto-capture-v1://10.0.0.1:1234" + suffix + "?x=1",
                     "cfmoto-capture-v1://10.0.0.1:1234" + suffix.uppercased(), String(repeating: "a", count: 257)] {
            XCTAssertThrowsError(try ReceiverConfiguration(code: code))
        }
        _ = try ReceiverConfiguration(code: "cfmoto-capture-v1://127.0.0.1:1234" + suffix, loopbackTest: true)
        XCTAssertThrowsError(try ReceiverConfiguration(code: "cfmoto-capture-v1://10.0.0.1:1234" + suffix, loopbackTest: true))
    }

    func testHeldWorkerAdmitsOnlyOneFrameAndStopPurgesBeforeLateWork() throws {
        let queue = DispatchQueue(label: "capture-test-held")
        queue.suspend()
        let settled = expectation(description: "worker settled")
        let session = try CapturedVideoSession(generation: 1, worker: queue, ended: { _ in XCTFail("Unexpected encoder error") }, settled: { settled.fulfill() })
        let buffer = try SyntheticFrameSource(width: 800, height: 384).frame(sequence: 0)
        XCTAssertTrue(session.begin())
        for index in 0..<100 { session.offer(buffer, presentationTime: CMTime(value: Int64(index), timescale: 30)) }
        XCTAssertEqual(session.snapshot().dropped, 99)
        XCTAssertEqual(session.snapshot().encoded, 0)
        session.stop(); session.stop()
        XCTAssertFalse(session.begin()); XCTAssertEqual(session.snapshot().queued, 0)
        queue.resume()
        wait(for: [settled], timeout: 5)
        XCTAssertEqual(session.snapshot().encoded, 0); XCTAssertEqual(session.snapshot().sent, 0)
    }

    func testStopBeforeBeginCannotConnectOrAdmitLaterSamples() throws {
        let settled = expectation(description: "settled")
        let session = try CapturedVideoSession(generation: 1, worker: DispatchQueue(label: "capture-test"), ended: { _ in }, settled: { settled.fulfill() })
        session.stop(); XCTAssertFalse(session.begin())
        session.offer(try SyntheticFrameSource(width: 800, height: 384).frame(sequence: 0), presentationTime: .zero)
        wait(for: [settled], timeout: 5)
        XCTAssertEqual(session.snapshot(), { var value = CaptureVideoSnapshot(); value.status = "Stopped"; return value }())
    }

    func testConcurrentStopCannotOvertakeAdmittedFrameEnqueue() throws {
        let worker = DispatchQueue(label: "capture-test-enqueue-order")
        worker.suspend()
        let admitted = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0), stopped = DispatchSemaphore(value: 0)
        let settled = expectation(description: "settled after retired frame")
        let session = try CapturedVideoSession(generation: 1, worker: worker, ended: { _ in }, settled: { settled.fulfill() }, beforeEnqueue: {
            admitted.signal(); _ = release.wait(timeout: .now() + 5)
        })
        XCTAssertTrue(session.begin())
        DispatchQueue(label: "capture-test-offer").async {
            do { session.offer(try SyntheticFrameSource(width: 800, height: 384).frame(sequence: 0), presentationTime: .zero) }
            catch { XCTFail("Fixture failure") }
        }
        XCTAssertEqual(admitted.wait(timeout: .now() + 5), .success)
        DispatchQueue(label: "capture-test-stop").async { session.stop(); stopped.signal() }
        XCTAssertEqual(stopped.wait(timeout: .now() + 0.05), .timedOut)
        release.signal()
        XCTAssertEqual(stopped.wait(timeout: .now() + 5), .success)
        worker.resume()
        wait(for: [settled], timeout: 5)
        XCTAssertEqual(session.snapshot().encoded, 0); XCTAssertFalse(session.begin())
    }

    func testNonNumericAndRegressingTimestampsAreNotEncoded() throws {
        let queue = DispatchQueue(label: "capture-test-timestamps")
        let settled = expectation(description: "settled")
        let session = try CapturedVideoSession(generation: 1, worker: queue, ended: { _ in XCTFail("Unexpected encoder error") }, settled: { settled.fulfill() })
        let buffer = try SyntheticFrameSource(width: 800, height: 384).frame(sequence: 0)
        XCTAssertTrue(session.begin())
        session.offer(buffer, presentationTime: .invalid)
        session.offer(buffer, presentationTime: .positiveInfinity)
        session.offer(buffer, presentationTime: CMTime(value: 30, timescale: 30))
        queue.sync {}
        session.offer(buffer, presentationTime: .zero)
        session.offer(buffer, presentationTime: CMTime(value: 30, timescale: 30))
        XCTAssertEqual(session.snapshot().encoded, 1); XCTAssertEqual(session.snapshot().dropped, 4)
        session.stop(); wait(for: [settled], timeout: 5)
    }

    func testEncoderIssueIncludesOnlyFixedCategoriesOrNumericStatus() {
        let cases: [(VideoError, String)] = [
            (.frameworkFailure(-12915), "framework error -12915"),
            (.frameworkOperationFailure(.submit, -12903), "submit error -12903"),
            (.invalidConfiguration, "invalid configuration"), (.invalidFrame, "invalid frame"),
            (.invalidNAL, "invalid encoded data"), (.frameTooLarge, "frame size limit"),
            (.missingOutput, "missing output"), (.frameDropped, "frame dropped")
        ]
        for (error, detail) in cases {
            XCTAssertEqual(CapturedVideoSession.encoderIssue(error), "Capture encoder stopped (\(detail))")
        }
        let privateError = NSError(domain: "invented-private-domain", code: 1,
                                   userInfo: [NSLocalizedDescriptionKey: "invented-private-content"])
        XCTAssertEqual(CapturedVideoSession.encoderIssue(privateError), "Capture encoder stopped (unknown error)")
    }

    func testEncoderFailureReportsReasonAndRemainsTerminal() throws {
        let worker = DispatchQueue(label: "capture-test-invalid-frame")
        let ended = expectation(description: "sanitized encoder reason")
        let settled = expectation(description: "failed worker settled")
        let session = try CapturedVideoSession(generation: 1, worker: worker, ended: {
            XCTAssertEqual($0, "Capture encoder stopped (invalid frame)"); ended.fulfill()
        }, settled: { settled.fulfill() })
        XCTAssertTrue(session.begin())
        var oversized: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 3074, 16, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &oversized), kCVReturnSuccess)
        session.offer(try XCTUnwrap(oversized), presentationTime: .zero)
        wait(for: [ended, settled], timeout: 5)
        XCTAssertFalse(session.begin()); XCTAssertEqual(session.snapshot().queued, 0)
        session.offer(try SyntheticFrameSource(width: 800, height: 384).frame(sequence: 1), presentationTime: CMTime(value: 1, timescale: 30))
        worker.sync {}
        XCTAssertEqual(session.snapshot().encoded, 0); XCTAssertEqual(session.snapshot().sent, 0)
    }

    func testSingleInvalidSessionPurgesAndRestartsWithFreshNativeIDR() throws {
        let worker = DispatchQueue(label: "capture-test-recovery")
        let fixture = RecoveryFixture(failures: [3: .frameworkOperationFailure(.submit, kVTInvalidSessionErr)])
        let settled = expectation(description: "settled")
        let session = try CapturedVideoSession(generation: 1, worker: worker, ended: { _ in XCTFail("Recovery must keep capture active") },
            settled: { settled.fulfill() }, makeEncoder: { try fixture.make($0) })
        let source = try SyntheticFrameSource(width: 800, height: 384)
        XCTAssertTrue(session.begin())
        for index in 0..<3 {
            session.offer(try source.frame(sequence: UInt64(index)), presentationTime: CMTime(value: Int64(index), timescale: 30))
            worker.sync {}
        }
        XCTAssertEqual(session.snapshot().encoded, 2); XCTAssertEqual(session.snapshot().queued, 0)
        XCTAssertEqual(session.snapshot().encoderResets, 1); XCTAssertEqual(session.snapshot().dropped, 1)
        XCTAssertEqual(session.snapshot().encoderResetOperation, .submit)
        XCTAssertEqual(fixture.builds, 1); XCTAssertNil(session.pull())
        session.offer(try source.frame(sequence: 3), presentationTime: CMTime(value: 3, timescale: 30)); worker.sync {}
        XCTAssertEqual(fixture.builds, 2); XCTAssertEqual(fixture.submissions.count, 4)
        XCTAssertEqual(fixture.submissions.map { $0.0 }, [0, 1, 2, 2])
        XCTAssertEqual(fixture.submissions.map { $0.1.value }, [0, 1, 2, 3])
        XCTAssertEqual(fixture.submissions.map { $0.2 }, [true, false, false, true])
        let bytes = Array(try XCTUnwrap(session.pull()))
        let types = (0..<max(0, bytes.count - 4)).compactMap { index -> UInt8? in
            Array(bytes[index..<index + 4]) == [0, 0, 0, 1] ? bytes[index + 4] & 31 : nil
        }
        XCTAssertEqual(Array(types.prefix(2)), [7, 8])
        XCTAssertEqual(types.first { [1, 5].contains($0) }, 5)
        try verifyIndependentDecode(Data(bytes))
        session.stop(); wait(for: [settled], timeout: 5)
    }

    private func verifyIndependentDecode(_ bytes: Data) throws {
        let process = Process(), input = Pipe(), output = Pipe(), finished = DispatchSemaphore(value: 0)
        process.executableURL = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("VideoInspector")
        process.arguments = ["--capture"]; process.standardInput = input; process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in finished.signal() }
        try process.run()
        defer {
            if process.isRunning { process.terminate(); _ = finished.wait(timeout: .now() + 5) }
            try? input.fileHandleForWriting.close(); try? output.fileHandleForReading.close()
        }
        let length = UInt32(bytes.count)
        try input.fileHandleForWriting.write(contentsOf: Data((0..<4).map { UInt8(truncatingIfNeeded: length >> (8 * $0)) }) + bytes)
        try input.fileHandleForWriting.close()
        guard finished.wait(timeout: .now() + 5) == .success else { XCTFail("Independent decoder deadline"); return }
        XCTAssertEqual(process.terminationStatus, 0)
        let summary = try JSONSerialization.jsonObject(with: XCTUnwrap(output.fileHandleForReading.read(upToCount: 513))) as? [String: Int]
        XCTAssertEqual(summary, ["decoded": 1, "width": 800, "height": 384])
    }

    func testRepeatedInvalidSessionAndReplacementCreationFailureAreTerminal() throws {
        for failBuild in [false, true] {
            let worker = DispatchQueue(label: "capture-test-budget")
            let fixture = RecoveryFixture(failures: [1: .frameworkOperationFailure(.callback, kVTInvalidSessionErr),
                                                     2: .frameworkOperationFailure(.submit, kVTInvalidSessionErr)])
            if failBuild { fixture.failingBuild = 2 }
            let ended = expectation(description: "terminal repeated failure"), settled = expectation(description: "settled")
            let session = try CapturedVideoSession(generation: 1, worker: worker, ended: {
                XCTAssertEqual($0, "Capture encoder stopped (\(failBuild ? "create" : "submit") error -12903)"); ended.fulfill()
            }, settled: { settled.fulfill() }, makeEncoder: { try fixture.make($0) })
            XCTAssertTrue(session.begin())
            let source = try SyntheticFrameSource(width: 800, height: 384)
            for index in 0..<2 {
                session.offer(try source.frame(sequence: UInt64(index)), presentationTime: CMTime(value: Int64(index), timescale: 30)); worker.sync {}
            }
            wait(for: [ended, settled], timeout: 5)
            XCTAssertEqual(session.snapshot().encoderResets, 1); XCTAssertEqual(session.snapshot().queued, 0)
            XCTAssertFalse(session.begin()); XCTAssertEqual(fixture.builds, 2)
            session.offer(try source.frame(sequence: 2), presentationTime: CMTime(value: 2, timescale: 30)); worker.sync {}
            XCTAssertEqual(fixture.builds, 2)
        }
    }

    func testInitialConstructionAndUnrelatedNativeFailuresDoNotRecover() throws {
        let failures: [VideoError] = [.frameworkOperationFailure(.submit, -12915),
            .frameworkOperationFailure(.sampleCopy, -12903), .frameworkOperationFailure(.parameterSets, -12903),
            .frameworkFailure(-12903), .frameDropped]
        for error in failures {
            let worker = DispatchQueue(label: "capture-test-ineligible")
            let fixture = RecoveryFixture(failures: [1: error])
            let settled = expectation(description: "settled")
            let session = try CapturedVideoSession(generation: 1, worker: worker, ended: {
                XCTAssertEqual($0, CapturedVideoSession.encoderIssue(error))
            }, settled: { settled.fulfill() }, makeEncoder: { try fixture.make($0) })
            XCTAssertTrue(session.begin())
            session.offer(try SyntheticFrameSource(width: 800, height: 384).frame(sequence: 0), presentationTime: .zero)
            wait(for: [settled], timeout: 5)
            XCTAssertEqual(session.snapshot().encoderResets, 0); XCTAssertFalse(session.begin())
        }
        let fixture = RecoveryFixture(failures: [:]); fixture.failingBuild = 1
        let settled = expectation(description: "failed initial construction settled")
        let session = try CapturedVideoSession(generation: 1, worker: DispatchQueue(label: "capture-test-initial"), ended: {
            XCTAssertEqual($0, "Capture encoder stopped (create error -12903)")
        }, settled: { settled.fulfill() }, makeEncoder: { try fixture.make($0) })
        XCTAssertTrue(session.begin())
        session.offer(try SyntheticFrameSource(width: 800, height: 384).frame(sequence: 0), presentationTime: .zero)
        wait(for: [settled], timeout: 5)
        XCTAssertEqual(session.snapshot().encoderResets, 0); XCTAssertEqual(fixture.builds, 1)
    }

    func testStopWinsBeforeRecoveryAndDuringReplacementConstruction() throws {
        for duringBuild in [false, true] {
            let worker = DispatchQueue(label: "capture-test-recovery-stop")
            let fixture = RecoveryFixture(failures: [1: .frameworkOperationFailure(.submit, kVTInvalidSessionErr)])
            if duringBuild { fixture.heldBuild = 2 } else { fixture.heldSubmission = 1 }
            let settled = expectation(description: "settled")
            let session = try CapturedVideoSession(generation: 1, worker: worker, ended: { _ in XCTFail("Stop must suppress retired error") },
                settled: { settled.fulfill() }, makeEncoder: { try fixture.make($0) })
            let source = try SyntheticFrameSource(width: 800, height: 384)
            XCTAssertTrue(session.begin())
            session.offer(try source.frame(sequence: 0), presentationTime: .zero)
            if duringBuild {
                worker.sync {}
                session.offer(try source.frame(sequence: 1), presentationTime: CMTime(value: 1, timescale: 30))
            }
            XCTAssertEqual(fixture.held.wait(timeout: .now() + 5), .success)
            session.stop(); fixture.release.signal()
            wait(for: [settled], timeout: 5)
            XCTAssertEqual(fixture.submissions.count, 1); XCTAssertEqual(session.snapshot().encoded, 0)
            XCTAssertEqual(session.snapshot().encoderResets, duringBuild ? 1 : 0)
            XCTAssertEqual(session.snapshot().queued, 0); XCTAssertFalse(session.begin())
        }
    }

    func testReplacementRequiresKeyframeAndPreservesOriginalPixelFormat() throws {
        for wrongFormat in [false, true] {
            let worker = DispatchQueue(label: "capture-test-restart-contract")
            let fixture = RecoveryFixture(failures: [1: .frameworkOperationFailure(.completeFrames, kVTInvalidSessionErr)])
            fixture.nonKeyframeSubmission = 2
            let settled = expectation(description: "settled")
            let session = try CapturedVideoSession(generation: 1, worker: worker, ended: {
                XCTAssertEqual($0, "Capture encoder stopped (\(wrongFormat ? "invalid frame" : "invalid encoded data"))")
            }, settled: { settled.fulfill() }, makeEncoder: { try fixture.make($0) })
            let source = try SyntheticFrameSource(width: 800, height: 384)
            XCTAssertTrue(session.begin()); session.offer(try source.frame(sequence: 0), presentationTime: .zero); worker.sync {}
            var alternate: CVPixelBuffer?
            XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 800, 384, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                                              nil, &alternate), kCVReturnSuccess)
            session.offer(try wrongFormat ? XCTUnwrap(alternate) : source.frame(sequence: 1), presentationTime: CMTime(value: 1, timescale: 30))
            wait(for: [settled], timeout: 5)
            XCTAssertNil(session.pull()); XCTAssertEqual(session.snapshot().encoderResets, 1)
            XCTAssertEqual(session.snapshot().encoded, 0); XCTAssertFalse(session.begin())
        }
    }
}
