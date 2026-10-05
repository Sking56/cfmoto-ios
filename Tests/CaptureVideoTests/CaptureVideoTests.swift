import CaptureReceiver
import CoreMedia
import Foundation
import OpenCFMotoVideo
import XCTest
@testable import CapturedVideo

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
        session.offer(try SyntheticFrameSource(width: 16, height: 16).frame(sequence: 0), presentationTime: .zero)
        wait(for: [ended, settled], timeout: 5)
        XCTAssertFalse(session.begin()); XCTAssertEqual(session.snapshot().queued, 0)
        session.offer(try SyntheticFrameSource(width: 800, height: 384).frame(sequence: 1), presentationTime: CMTime(value: 1, timescale: 30))
        worker.sync {}
        XCTAssertEqual(session.snapshot().encoded, 0); XCTAssertEqual(session.snapshot().sent, 0)
    }
}
