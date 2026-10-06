import CoreVideo
import Foundation
import XCTest
import CoreMedia
import CoreImage
import VideoToolbox
@testable import OpenCFMotoVideo
@testable import VideoInspector

final class VideoTests: XCTestCase {
    func testDashboardLabelSurvivesEncodeAndIndependentDecode() throws {
        let source = try SyntheticFrameSource(width: 800, height: 384, pattern: .dashboard)
        let encoder = try H264Encoder(width: 800, height: 384, framesPerSecond: 30)
        defer { encoder.close() }
        let unit = try encoder.encode(source.frame(sequence: 0), sequence: 0, generation: 1, forceKeyframe: true)
        let mailbox = PreviewMailbox()
        let decoder = ReceiverDecoder()
        let inspection = try decoder.decode(Array(unit.bytes), sequence: 0, preview: mailbox)
        XCTAssertEqual(inspection.width, 800); XCTAssertEqual(inspection.height, 384)
        let buffer = try XCTUnwrap(mailbox.take().0)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(buffer, .readOnly), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        var white = 0
        for y in 192..<288 {
            for x in 160..<640 {
                let offset = y * stride + x * 4
                if (0..<3).allSatisfy({ base[offset + $0] > 200 }) { white += 1 }
            }
        }
        XCTAssertGreaterThan(white, 1000)
        XCTAssertLessThan(white, 12000)
        if let directory = ProcessInfo.processInfo.environment["CFMOTO_SYNTHETIC_ARTIFACTS"] {
            let url = URL(fileURLWithPath: directory).appendingPathComponent("hello-450nk-decoded.png")
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try CIContext().writePNGRepresentation(of: CIImage(cvPixelBuffer: buffer), to: url,
                                                  format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        }
    }

    private func unit(_ number: UInt64, keyframe: Bool = false, generation: UInt64 = 1, size: Int = 2) -> EncodedAccessUnit {
        EncodedAccessUnit(bytes: Data(repeating: UInt8(truncatingIfNeeded: number), count: size),
                          isKeyframe: keyframe, sequence: number, generation: generation)
    }

    func testAnnexBExactBytesAndIDRParameterSets() throws {
        let access = try AnnexB.accessUnit(lengthPrefixed: Data([0, 0, 0, 2, 0x65, 0xab]), lengthBytes: 4,
                                          parameterSets: [Data([0x67, 1]), Data([0x68, 2])], sequence: 0, generation: 7)
        XCTAssertEqual(access.bytes, Data([0, 0, 0, 1, 0x67, 1, 0, 0, 0, 1, 0x68, 2, 0, 0, 0, 1, 0x65, 0xab]))
        XCTAssertTrue(access.isKeyframe); XCTAssertEqual(access.generation, 7)
        for width in [1, 2, 4] {
            let frame = try AnnexB.accessUnit(lengthPrefixed: Data(repeating: 0, count: width - 1) + Data([1, 0x41]),
                                             lengthBytes: width, parameterSets: [], sequence: 1, generation: 7)
            XCTAssertEqual(frame.bytes, Data([0, 0, 0, 1, 0x41])); XCTAssertFalse(frame.isKeyframe)
        }
    }

    func testAnnexBRejectsMalformedLengthsForbiddenBitsAndMissingSets() {
        for bytes in [Data(), Data([0]), Data([0, 0, 0, 0]), Data([0xff, 0xff, 0xff, 0xff]),
                      Data([0, 0, 0, 2, 0x41]), Data([0, 0, 0, 1, 0x80]), Data([0, 0, 0, 1, 0x65])] {
            XCTAssertThrowsError(try AnnexB.accessUnit(lengthPrefixed: bytes, lengthBytes: 4, parameterSets: [], sequence: 0, generation: 1))
        }
        XCTAssertThrowsError(try AnnexB.accessUnit(lengthPrefixed: Data([1, 0x41]), lengthBytes: 3, parameterSets: [], sequence: 0, generation: 1))
    }

    func testQueueOverflowInvalidatesDependentChainUntilFreshIDR() throws {
        var queue = try FrameQueue(maximumFrames: 2, maximumBytes: 8)
        queue.start(generation: 1)
        XCTAssertEqual(queue.admit(unit(0)), .needsKeyframe)
        XCTAssertEqual(queue.admit(unit(1, keyframe: true)), .accepted)
        XCTAssertEqual(queue.admit(unit(2)), .accepted)
        XCTAssertEqual(queue.admit(unit(3)), .needsKeyframe)
        XCTAssertEqual(queue.count, 0); XCTAssertNil(queue.pull()); XCTAssertTrue(queue.waitingForKeyframe)
        XCTAssertEqual(queue.admit(unit(4)), .needsKeyframe)
        XCTAssertEqual(queue.admit(unit(5, keyframe: true)), .accepted)
        XCTAssertEqual(queue.pull()?.sequence, 5)
    }

    func testQueueByteBudgetStartStopAndStaleGeneration() throws {
        var queue = try FrameQueue(maximumFrames: 3, maximumBytes: 5)
        XCTAssertEqual(queue.admit(unit(0, keyframe: true)), .ignored)
        queue.start(generation: 1)
        XCTAssertEqual(queue.admit(unit(0, keyframe: true, size: 4)), .accepted)
        XCTAssertEqual(queue.admit(unit(1)), .needsKeyframe)
        XCTAssertEqual(queue.bufferedByteCount, 0)
        XCTAssertEqual(queue.admit(unit(2, keyframe: true, size: 6)), .needsKeyframe)
        XCTAssertEqual(queue.admit(unit(3, keyframe: true)), .accepted)
        queue.start(generation: 2)
        XCTAssertEqual(queue.admit(unit(4, keyframe: true)), .ignored)
        XCTAssertNil(queue.pull())
        XCTAssertEqual(queue.admit(unit(5, keyframe: true, generation: 2)), .accepted)
        queue.stop(); queue.stop()
        XCTAssertEqual(queue.admit(unit(6, keyframe: true, generation: queue.generation)), .ignored)
        XCTAssertEqual(queue.count, 0)
        XCTAssertThrowsError(try FrameQueue(maximumFrames: 0))
    }

    func testSyntheticGeometryAndMovingPixelBuffer() throws {
        XCTAssertThrowsError(try SyntheticFrameSource(width: 15, height: 384))
        let source = try SyntheticFrameSource(width: 800, height: 384)
        let first = try source.frame(sequence: 0), second = try source.frame(sequence: 1)
        XCTAssertEqual(CVPixelBufferGetWidth(first), 800)
        XCTAssertEqual(CVPixelBufferGetHeight(first), 384)
        XCTAssertEqual(CVPixelBufferGetPixelFormatType(first), kCVPixelFormatType_32BGRA)
        for (buffer, expected) in [(first, UInt8(240)), (second, UInt8(20))] {
            XCTAssertEqual(CVPixelBufferLockBaseAddress(buffer, .readOnly), kCVReturnSuccess)
            let row = CVPixelBufferGetBaseAddress(buffer)!.advanced(by: 336 * CVPixelBufferGetBytesPerRow(buffer)).assumingMemoryBound(to: UInt8.self)
            XCTAssertEqual(row[0], expected)
            CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
        }
    }

    func testPostSubmissionFlushFailurePermanentlyClosesEncoder() throws {
        let source = try SyntheticFrameSource(width: 800, height: 384)
        var submissions = 0
        let encoder = try H264Encoder(width: 800, height: 384, framesPerSecond: 30, submit: { session, buffer, time, duration, properties, output in
            submissions += 1
            return VTCompressionSessionEncodeFrame(session, imageBuffer: buffer, presentationTimeStamp: time, duration: duration,
                                                    frameProperties: properties, infoFlagsOut: nil, outputHandler: output)
        }, flush: { _ in -12900 })
        XCTAssertThrowsError(try encoder.encode(source.frame(sequence: 0), sequence: 0, generation: 1, forceKeyframe: true)) {
            XCTAssertEqual($0 as? VideoError, .frameworkOperationFailure(.completeFrames, -12900))
        }
        XCTAssertThrowsError(try encoder.encode(source.frame(sequence: 1), sequence: 1, generation: 1, forceKeyframe: false)) {
            XCTAssertEqual($0 as? VideoError, .invalidFrame)
        }
        XCTAssertEqual(submissions, 1)
    }

    func testMissingOutputAndSubmissionFailureAreTerminal() throws {
        let source = try SyntheticFrameSource(width: 800, height: 384)
        for status: OSStatus in [noErr, -12900] {
            let encoder = try H264Encoder(width: 800, height: 384, framesPerSecond: 30, submit: { _, _, _, _, _, output in
                output(noErr, [], nil)
                return status
            }, flush: { _ in noErr })
            XCTAssertThrowsError(try encoder.encode(source.frame(sequence: 0), sequence: 0, generation: 1, forceKeyframe: true)) {
                XCTAssertEqual($0 as? VideoError, status == noErr ? .missingOutput : .frameworkOperationFailure(.submit, status))
            }
            XCTAssertThrowsError(try encoder.encode(source.frame(sequence: 1), sequence: 1, generation: 1, forceKeyframe: false)) {
                XCTAssertEqual($0 as? VideoError, .invalidFrame)
            }
        }
    }

    func testPixelFormatAndRealPresentationTimeValidation() throws {
        XCTAssertThrowsError(try H264Encoder(width: 800, height: 384, framesPerSecond: 30, pixelFormat: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange))
        let source = try SyntheticFrameSource(width: 800, height: 384)
        let encoder = try H264Encoder(width: 800, height: 384, framesPerSecond: 30)
        let frame = try source.frame(sequence: 0)
        XCTAssertThrowsError(try encoder.encode(frame, sequence: 0, generation: 1, forceKeyframe: true, presentationTime: .invalid))
        _ = try encoder.encode(frame, sequence: 0, generation: 1, forceKeyframe: true, presentationTime: CMTime(value: 300, timescale: 30))
        for time in [CMTime(value: 300, timescale: 30), .zero, .positiveInfinity] {
            XCTAssertThrowsError(try encoder.encode(frame, sequence: 1, generation: 1, forceKeyframe: false, presentationTime: time))
        }
        _ = try encoder.encode(frame, sequence: 1, generation: 1, forceKeyframe: false, presentationTime: CMTime(value: 301, timescale: 30))
        encoder.close()
    }

    func testOutputCallbackDistinguishesFrameworkFailureDroppedFrameAndMissingSample() throws {
        let source = try SyntheticFrameSource(width: 800, height: 384)
        let cases: [(OSStatus, VTEncodeInfoFlags, VideoError)] = [
            (-12915, [], .frameworkOperationFailure(.callback, -12915)),
            (noErr, .frameDropped, .frameDropped), (noErr, [], .missingOutput)
        ]
        for (status, flags, expected) in cases {
            let encoder = try H264Encoder(width: 800, height: 384, framesPerSecond: 30,
                submit: { _, _, _, _, _, output in output(status, flags, nil); return noErr },
                flush: { _ in noErr })
            XCTAssertThrowsError(try encoder.encode(source.frame(sequence: 0), sequence: 0, generation: 1, forceKeyframe: true)) {
                XCTAssertEqual($0 as? VideoError, expected)
            }
            XCTAssertThrowsError(try encoder.encode(source.frame(sequence: 1), sequence: 1, generation: 1, forceKeyframe: true)) {
                XCTAssertEqual($0 as? VideoError, .invalidFrame)
            }
        }
    }

    func testNativeInvalidatedSessionIsDiagnosedAtSubmissionAndCannotBeReused() throws {
        let source = try SyntheticFrameSource(width: 800, height: 384)
        let encoder = try H264Encoder(width: 800, height: 384, framesPerSecond: 30, submit: { session, buffer, time, duration, properties, output in
            VTCompressionSessionInvalidate(session)
            return VTCompressionSessionEncodeFrame(session, imageBuffer: buffer, presentationTimeStamp: time,
                duration: duration, frameProperties: properties, infoFlagsOut: nil, outputHandler: output)
        }, flush: { VTCompressionSessionCompleteFrames($0, untilPresentationTimeStamp: .invalid) })
        XCTAssertThrowsError(try encoder.encode(source.frame(sequence: 0), sequence: 0, generation: 1, forceKeyframe: true)) {
            XCTAssertEqual($0 as? VideoError, .frameworkOperationFailure(.submit, kVTInvalidSessionErr))
        }
        XCTAssertThrowsError(try encoder.encode(source.frame(sequence: 1), sequence: 1, generation: 1, forceKeyframe: true)) {
            XCTAssertEqual($0 as? VideoError, .invalidFrame)
        }
    }

    func testLateRetiredCallbackCannotAffectReplacementOutput() throws {
        let source = try SyntheticFrameSource(width: 800, height: 384)
        var retired: VTCompressionOutputHandler?
        let old = try H264Encoder(width: 800, height: 384, framesPerSecond: 30, submit: { _, _, _, _, _, output in
            retired = output; return kVTInvalidSessionErr
        }, flush: { _ in noErr })
        XCTAssertThrowsError(try old.encode(source.frame(sequence: 0), sequence: 0, generation: 1, forceKeyframe: true))
        let replacement = try H264Encoder(width: 800, height: 384, framesPerSecond: 30)
        let first = try replacement.encode(source.frame(sequence: 1), sequence: 1, generation: 1, forceKeyframe: true)
        retired?(noErr, [], nil)
        XCTAssertTrue(first.isKeyframe)
        XCTAssertFalse(try replacement.encode(source.frame(sequence: 2), sequence: 2, generation: 1, forceKeyframe: false).bytes.isEmpty)
        replacement.close()
    }
}
