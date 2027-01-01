import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import OpenCFMotoVideo
import XCTest
import VideoToolbox
@testable import CapturedVideo
@testable import VideoInspector

// Built and inspected only across serial-worker synchronization in the recovery test.
private final class RotationRecoveryFactory: @unchecked Sendable {
    var builds = 0
    func make(_ format: OSType) throws -> any CapturedVideoEncoding {
        builds += 1
        return try builds == 1 ? InvalidRotationEncoder() : H264Encoder(width: 800, height: 384, framesPerSecond: 30, pixelFormat: format)
    }
}

private final class InvalidRotationEncoder: CapturedVideoEncoding {
    func encode(_ buffer: CVPixelBuffer, sequence: UInt64, generation: UInt64, forceKeyframe: Bool,
                presentationTime: CMTime?) throws -> EncodedAccessUnit {
        throw VideoError.frameworkOperationFailure(.submit, kVTInvalidSessionErr)
    }
    func close() {}
}

final class OrientationTests: XCTestCase {
    private let keys = CaptureLayoutKeys(orientation: "test.videoOrientation", contentRect: "test.contentRect", scaleFactor: "test.scaleFactor")
    private let rectangle = CGRect(x: 300, y: 24, width: 160, height: 320)
    private let largeRectangle = CGRect(x: 32, y: 0, width: 736, height: 1600)
    private let colors = [[240, 20, 20], [20, 240, 20], [20, 20, 240], [240, 240, 20]]
    private let gray = [220, 160, 100, 40]
    private let orders = [[0, 1, 2, 3], [1, 0, 3, 2], [3, 2, 1, 0], [2, 3, 0, 1],
                          [0, 2, 1, 3], [1, 3, 0, 2], [3, 1, 2, 0], [2, 0, 3, 1]]

    // Invented, off-center portrait content with asymmetric corners and black capture padding.
    private func source(nv12: Bool = false, captureOrientation: Int = 1) throws -> CVPixelBuffer {
        var created: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 800, 384,
            nv12 ? kCVPixelFormatType_420YpCbCr8BiPlanarFullRange : kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &created), kCVReturnSuccess)
        let buffer = try XCTUnwrap(created)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(buffer, []), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        if nv12 {
            let chroma = try XCTUnwrap(CVPixelBufferGetBaseAddressOfPlane(buffer, 1))
            memset(chroma, 128, CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * 192)
        }
        let base = try XCTUnwrap(nv12 ? CVPixelBufferGetBaseAddressOfPlane(buffer, 0) : CVPixelBufferGetBaseAddress(buffer))
        let stride = nv12 ? CVPixelBufferGetBytesPerRowOfPlane(buffer, 0) : CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<384 {
            for x in 0..<800 {
                let inside = rectangle.contains(CGPoint(x: x, y: y))
                // Construct rotated capture pixels from known upright corners without Core Image transforms.
                let localX = x - Int(rectangle.minX), localY = y - Int(rectangle.minY)
                let upright: (x: Int, y: Int, width: Int, height: Int)
                switch captureOrientation {
                case 6: upright = (localY, 159 - localX, 320, 160)
                case 8: upright = (319 - localY, localX, 320, 160)
                default: upright = (localX, localY, 160, 320)
                }
                let corner = (upright.y >= upright.height / 2 ? 2 : 0) + (upright.x >= upright.width / 2 ? 1 : 0)
                if nv12 {
                    base.storeBytes(of: UInt8(inside ? gray[corner] : 0), toByteOffset: y * stride + x, as: UInt8.self)
                } else {
                    let pixel = base.advanced(by: y * stride + x * 4).assumingMemoryBound(to: UInt8.self)
                    let rgb = inside ? colors[corner] : [0, 0, 0]
                    pixel[0] = UInt8(rgb[2]); pixel[1] = UInt8(rgb[1]); pixel[2] = UInt8(rgb[0]); pixel[3] = 255
                }
            }
        }
        return buffer
    }

    private func rgb(_ buffer: CVPixelBuffer, x: Int, y: Int) throws -> [Int] {
        XCTAssertEqual(CVPixelBufferGetPixelFormatType(buffer), kCVPixelFormatType_32BGRA)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(buffer, .readOnly), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let pixel = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
            .advanced(by: y * CVPixelBufferGetBytesPerRow(buffer) + x * 4).assumingMemoryBound(to: UInt8.self)
        return [Int(pixel[2]), Int(pixel[1]), Int(pixel[0])]
    }

    private func largeSource(nv12: Bool = false, captureOrientation: Int = 1,
                             width: Int = CapturedVideoSession.captureWidth, height: Int = CapturedVideoSession.captureHeight,
                             contentRect: CGRect? = nil) throws -> CVPixelBuffer {
        let rect = contentRect ?? largeRectangle
        var created: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, width, height,
            nv12 ? kCVPixelFormatType_420YpCbCr8BiPlanarFullRange : kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &created), kCVReturnSuccess)
        let buffer = try XCTUnwrap(created)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(buffer, []), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        if nv12 {
            memset(try XCTUnwrap(CVPixelBufferGetBaseAddressOfPlane(buffer, 1)), 128,
                   CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * CVPixelBufferGetHeightOfPlane(buffer, 1))
        }
        let base = try XCTUnwrap(nv12 ? CVPixelBufferGetBaseAddressOfPlane(buffer, 0) : CVPixelBufferGetBaseAddress(buffer))
        let stride = nv12 ? CVPixelBufferGetBytesPerRowOfPlane(buffer, 0) : CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<height {
            for x in 0..<width {
                let inside = rect.contains(CGPoint(x: x, y: y))
                let localX = x - Int(rect.minX), localY = y - Int(rect.minY)
                let upright: (x: Int, y: Int, width: Int, height: Int)
                switch captureOrientation {
                case 6: upright = (localY, 735 - localX, 1600, 736)
                case 8: upright = (1599 - localY, localX, 1600, 736)
                default: upright = (localX, localY, 736, 1600)
                }
                let corner = (upright.y >= upright.height / 2 ? 2 : 0) + (upright.x >= upright.width / 2 ? 1 : 0)
                let detail = captureOrientation != 1 && (512..<768).contains(upright.x) && (300..<380).contains(upright.y)
                let level = detail ? ((upright.x - 512) / 8 % 2 == 0 ? 220 : 40) : gray[corner]
                if nv12 {
                    base.storeBytes(of: UInt8(inside ? level : 0), toByteOffset: y * stride + x, as: UInt8.self)
                } else {
                    let pixel = base.advanced(by: y * stride + x * 4).assumingMemoryBound(to: UInt8.self)
                    let color = !inside ? [0, 0, 0] : detail ? Array(repeating: level, count: 3) : colors[corner]
                    pixel[0] = UInt8(color[2]); pixel[1] = UInt8(color[1]); pixel[2] = UInt8(color[0]); pixel[3] = 255
                }
            }
        }
        return buffer
    }

    private func verifyLarge(_ buffer: CVPixelBuffer, orientation: Int, nv12: Bool) throws {
        XCTAssertEqual(CVPixelBufferGetWidth(buffer), 800); XCTAssertEqual(CVPixelBufferGetHeight(buffer), 384)
        let points = orientation == 1 ? [(356, 96), (444, 96), (356, 288), (444, 288)]
            : [(200, 100), (600, 100), (200, 284), (600, 284)]
        for (index, point) in points.enumerated() {
            let expected = nv12 ? Array(repeating: gray[index], count: 3) : colors[index]
            for (value, actual) in zip(expected, try rgb(buffer, x: point.0, y: point.1)) {
                XCTAssertLessThanOrEqual(abs(value - actual), 25)
            }
        }
        if orientation == 1 { XCTAssertTrue(try rgb(buffer, x: 80, y: 192).allSatisfy { $0 < 12 }) }
        else {
            XCTAssertTrue(try rgb(buffer, x: 400, y: 0).allSatisfy { $0 < 12 })
            for stripe in 0..<16 {
                let expected = stripe % 2 == 0 ? 220 : 40
                for actual in try rgb(buffer, x: 258 + stripe * 4, y: 175) {
                    XCTAssertLessThanOrEqual(abs(expected - actual), 40, "Fine stripe \(stripe), orientation \(orientation)")
                }
            }
        }
    }

    private func sampleBuffer(_ buffer: CVPixelBuffer, sample: [String: Any] = [:],
                              bufferValues: [String: Any] = [:], propagate: Bool = true) throws -> CMSampleBuffer {
        var format: CMVideoFormatDescription?, created: CMSampleBuffer?
        XCTAssertEqual(CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault,
            imageBuffer: buffer, formatDescriptionOut: &format), noErr)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30),
                                       presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        XCTAssertEqual(CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer,
            formatDescription: try XCTUnwrap(format), sampleTiming: &timing, sampleBufferOut: &created), noErr)
        let result = try XCTUnwrap(created)
        for (key, value) in bufferValues {
            CMSetAttachment(result, key: key as CFString, value: value as CFTypeRef,
                            attachmentMode: propagate ? kCMAttachmentMode_ShouldPropagate : kCMAttachmentMode_ShouldNotPropagate)
        }
        if !sample.isEmpty {
            let array = try XCTUnwrap(CMSampleBufferGetSampleAttachmentsArray(result, createIfNecessary: true))
            let dictionary = unsafeBitCast(try XCTUnwrap(CFArrayGetValueAtIndex(array, 0)), to: CFMutableDictionary.self)
            for (key, value) in sample {
                CFDictionarySetValue(dictionary, Unmanaged.passUnretained(key as NSString).toOpaque(),
                                     Unmanaged.passUnretained(value as AnyObject).toOpaque())
            }
        }
        return result
    }

    private func verify(_ buffer: CVPixelBuffer, orientation: Int, nv12: Bool = false, tolerance: Int = 12,
                        expectedOrder: [Int]? = nil) throws {
        XCTAssertEqual(CVPixelBufferGetWidth(buffer), 800); XCTAssertEqual(CVPixelBufferGetHeight(buffer), 384)
        let width = orientation >= 5 ? 768 : 192
        let left = (800 - width) / 2
        let points = [(left + width / 4, 96), (left + width * 3 / 4, 96),
                      (left + width / 4, 288), (left + width * 3 / 4, 288)]
        for (index, point) in points.enumerated() {
            let corner = (expectedOrder ?? orders[orientation - 1])[index]
            let expected = nv12 ? Array(repeating: gray[corner], count: 3) : colors[corner]
            for (actual, value) in zip(try rgb(buffer, x: point.0, y: point.1), expected) {
                XCTAssertLessThanOrEqual(abs(actual - value), tolerance, "Orientation \(orientation), corner \(index)")
            }
        }
        XCTAssertTrue(try rgb(buffer, x: 0, y: 192).allSatisfy { $0 < 12 })
        // Landscape content must occupy both sides of the canvas, not retain portrait pillarboxing.
        if orientation >= 5 {
            XCTAssertTrue(try rgb(buffer, x: 80, y: 96).contains { $0 > 20 })
            XCTAssertTrue(try rgb(buffer, x: 720, y: 288).contains { $0 > 20 })
        }
    }

    func testAllCaptureOrientationsCropOnlyReportedPaddingAndFitWithoutStretching() throws {
        let normalizer = CaptureImageNormalizer()
        defer { normalizer.close() }
        let buffer = try source()
        for orientation in 1...8 {
            try autoreleasepool {
                let result = try normalizer.normalize(buffer,
                    layout: CaptureImageLayout(orientation: orientation, contentRect: rectangle))
                try verify(result, orientation: orientation)
            }
        }
    }

    func testOrientationChangesSurviveRealEncodingAndIndependentDecodingForBGRAAndNV12() throws {
        for nv12 in [false, true] {
            let buffer = try source(nv12: nv12)
            let worker = DispatchQueue(label: "capture-orientation-test")
            let settled = expectation(description: "settled")
            let session = try CapturedVideoSession(generation: 1, worker: worker,
                ended: { _ in XCTFail("Orientation changes must not stop capture") }, settled: { settled.fulfill() })
            let decoder = ReceiverDecoder(), mailbox = PreviewMailbox()
            XCTAssertTrue(session.begin())
            defer { session.stop(); mailbox.close() }
            for (index, orientation) in [1, 6, 8, 1, 3, 5, 7, 2, 4].enumerated() {
                session.offer(buffer, presentationTime: CMTime(value: Int64(index), timescale: 30),
                    layout: CaptureImageLayout(orientation: orientation, contentRect: rectangle))
                worker.sync {}
                let bytes = try XCTUnwrap(session.pull())
                let inspection = try decoder.decode(Array(bytes), sequence: index, preview: mailbox)
                XCTAssertEqual(inspection.width, 800); XCTAssertEqual(inspection.height, 384)
                let decoded = try XCTUnwrap(mailbox.take().0)
                try verify(decoded, orientation: orientation, nv12: nv12, tolerance: 25)
                if !nv12, index < 3, let folder = ProcessInfo.processInfo.environment["CFMOTO_ORIENTATION_TEST_ARTIFACTS"] {
                    let directory = URL(fileURLWithPath: folder, isDirectory: true)
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    try CIContext().writePNGRepresentation(of: CIImage(cvPixelBuffer: decoded),
                        to: directory.appendingPathComponent("synthetic-orientation-\(orientation).png"),
                        format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
                }
            }
            XCTAssertEqual(session.snapshot().encoderResets, 0)
            XCTAssertEqual(session.snapshot().encoded, 9)
            session.stop(); wait(for: [settled], timeout: 5)
            XCTAssertNil(session.pull()); XCTAssertEqual(session.snapshot().queued, 0)
        }
    }

    func testPointRectConversionAndStructuredAttachmentRepresentations() throws {
        XCTAssertEqual(CaptureImageLayout.rectangle(rectangle), rectangle)
        XCTAssertEqual(CaptureImageLayout.rectangle(rectangle.dictionaryRepresentation), rectangle)
        XCTAssertNil(CaptureImageLayout.rectangle("not a rectangle"))
        let points = CGRect(x: 150, y: 12, width: 80, height: 160)
        XCTAssertEqual(try CaptureImageLayout(contentRect: points, scaleFactor: 2).pixels(), rectangle)
        let normalizer = CaptureImageNormalizer()
        defer { normalizer.close() }
        try verify(normalizer.normalize(source(), layout: CaptureImageLayout(orientation: 6, contentRect: points, scaleFactor: 2)),
                   orientation: 6)
    }

    func testChromaticNV12OrientationKeepsColorsThroughIndependentDecode() throws {
        let buffer = try source(nv12: true)
        CVBufferSetAttachments(buffer, [kCVImageBufferColorPrimariesKey: kCVImageBufferColorPrimaries_ITU_R_709_2,
            kCVImageBufferTransferFunctionKey: kCVImageBufferTransferFunction_sRGB,
            kCVImageBufferYCbCrMatrixKey: kCVImageBufferYCbCrMatrix_ITU_R_709_2] as CFDictionary, .shouldPropagate)
        CIContext().render(CIImage(cvPixelBuffer: try source()), to: buffer,
            bounds: CGRect(x: 0, y: 0, width: 800, height: 384), colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        let worker = DispatchQueue(label: "capture-orientation-nv12-color")
        let settled = expectation(description: "settled")
        let session = try CapturedVideoSession(generation: 1, worker: worker,
            ended: { _ in XCTFail("Chromatic NV12 must remain encodable") }, settled: { settled.fulfill() })
        let decoder = ReceiverDecoder(), mailbox = PreviewMailbox()
        XCTAssertTrue(session.begin())
        for (index, orientation) in [1, 6, 8, 1].enumerated() {
            session.offer(buffer, presentationTime: CMTime(value: Int64(index), timescale: 30),
                layout: CaptureImageLayout(orientation: orientation, contentRect: rectangle))
            worker.sync {}
            _ = try decoder.decode(Array(XCTUnwrap(session.pull())), sequence: index, preview: mailbox)
            try verify(XCTUnwrap(mailbox.take().0), orientation: orientation, tolerance: 25)
        }
        session.stop(); mailbox.close(); wait(for: [settled], timeout: 5)
    }

    func testActualAttachmentParserDistinguishesAbsentFromPresentInvalidValues() throws {
        let normalizer = CaptureImageNormalizer(), buffer = try source()
        defer { normalizer.close() }
        let absent = CaptureImageLayout.attachments(orientation: nil, contentRect: nil, scaleFactor: nil)
        XCTAssertTrue(try normalizer.normalize(buffer, layout: absent) === buffer)
        let points = CGRect(x: 150, y: 12, width: 80, height: 160)
        let valid = CaptureImageLayout.attachments(orientation: NSNumber(value: 6),
            contentRect: points.dictionaryRepresentation, scaleFactor: NSNumber(value: 2))
        try verify(normalizer.normalize(buffer, layout: valid), orientation: 6)
        let invalid = [
            CaptureImageLayout.attachments(orientation: "6", contentRect: nil, scaleFactor: nil),
            CaptureImageLayout.attachments(orientation: NSNumber(value: 6.5), contentRect: nil, scaleFactor: nil),
            CaptureImageLayout.attachments(orientation: NSNumber(value: Double.nan), contentRect: nil, scaleFactor: nil),
            CaptureImageLayout.attachments(orientation: NSNumber(value: true), contentRect: nil, scaleFactor: nil),
            CaptureImageLayout.attachments(orientation: nil, contentRect: "malformed", scaleFactor: nil),
            CaptureImageLayout.attachments(orientation: nil, contentRect: ["Width": 160], scaleFactor: nil),
            CaptureImageLayout.attachments(orientation: nil, contentRect: NSNull(), scaleFactor: nil),
            CaptureImageLayout.attachments(orientation: nil, contentRect: nil, scaleFactor: "2"),
            CaptureImageLayout.attachments(orientation: nil, contentRect: nil, scaleFactor: NSNumber(value: true)),
            CaptureImageLayout.attachments(orientation: nil, contentRect: nil, scaleFactor: NSNumber(value: Double.infinity)),
            CaptureImageLayout.attachments(orientation: nil, contentRect: nil, scaleFactor: NSNumber(value: 0))
        ]
        for layout in invalid { XCTAssertThrowsError(try normalizer.normalize(buffer, layout: layout)) }
    }

    func testBufferLevelOrientationSurvivesActualSampleBufferReadAndIndependentDecode() throws {
        for nv12 in [false, true] {
            let buffer = try source(nv12: nv12), worker = DispatchQueue(label: "capture-layout-buffer")
            let settled = expectation(description: "settled")
            let session = try CapturedVideoSession(generation: 1, worker: worker,
                ended: { _ in XCTFail("Buffer-level orientation must remain encodable") }, settled: { settled.fulfill() })
            let decoder = ReceiverDecoder(), mailbox = PreviewMailbox()
            XCTAssertTrue(session.begin())
            for (index, orientation) in [1, 6, 8, 1].enumerated() {
                let sample = try sampleBuffer(buffer, sample: [keys.contentRect: rectangle.dictionaryRepresentation, keys.scaleFactor: 1],
                    bufferValues: [keys.orientation: orientation], propagate: index % 2 == 0)
                let layout = CaptureImageLayout.sampleBuffer(sample, keys: keys)
                XCTAssertEqual(layout.orientationSource, .buffer); XCTAssertEqual(layout.orientation, orientation)
                session.offer(buffer, presentationTime: CMTime(value: Int64(index), timescale: 30), layout: layout)
                worker.sync {}
                _ = try decoder.decode(Array(XCTUnwrap(session.pull())), sequence: index, preview: mailbox)
                try verify(XCTUnwrap(mailbox.take().0), orientation: orientation, nv12: nv12, tolerance: 25)
            }
            session.stop(); mailbox.close(); wait(for: [settled], timeout: 5)
            let final = session.snapshot()
            XCTAssertEqual(final.orientationSource, .buffer); XCTAssertEqual(final.orientationSummary, "1, 6, 8")
            XCTAssertEqual(final.normalized, 4); XCTAssertEqual(final.missingOrientation, 0)
            XCTAssertEqual(final.contentWidth, 160); XCTAssertEqual(final.contentHeight, 320)
            XCTAssertEqual(final.encoderResets, 0); XCTAssertNil(session.pull())
        }
    }

    func testBothCapturedQuarterTurnsReturnKnownUprightCornersAfterIndependentDecode() throws {
        for nv12 in [false, true] {
            let worker = DispatchQueue(label: "capture-upright-quarter-turns"), settled = expectation(description: "settled")
            let session = try CapturedVideoSession(generation: 1, worker: worker,
                ended: { _ in XCTFail("Quarter-turn correction must not stop capture") }, settled: { settled.fulfill() })
            let decoder = ReceiverDecoder(), mailbox = PreviewMailbox()
            XCTAssertTrue(session.begin())
            defer { session.stop(); mailbox.close() }
            for (index, orientation) in [1, 6, 8, 1].enumerated() {
                let buffer = try source(nv12: nv12, captureOrientation: orientation)
                let sample = try sampleBuffer(buffer, bufferValues: [keys.orientation: orientation,
                    keys.contentRect: rectangle.dictionaryRepresentation, keys.scaleFactor: 1], propagate: index % 2 == 0)
                let layout = CaptureImageLayout.sampleBuffer(sample, keys: keys)
                XCTAssertEqual(layout.orientation, orientation); XCTAssertEqual(layout.orientationSource, .buffer)
                session.offer(buffer, presentationTime: CMTime(value: Int64(index), timescale: 30), layout: layout)
                worker.sync {}
                _ = try decoder.decode(Array(XCTUnwrap(session.pull())), sequence: index, preview: mailbox)
                try verify(XCTUnwrap(mailbox.take().0), orientation: orientation, nv12: nv12, tolerance: 25,
                           expectedOrder: [0, 1, 2, 3])
            }
            session.stop(); wait(for: [settled], timeout: 5)
            let final = session.snapshot()
            XCTAssertEqual(final.orientationSummary, "1, 6, 8"); XCTAssertEqual(final.missingOrientation, 0)
            XCTAssertEqual(final.normalized, 4); XCTAssertEqual(final.encoded, 4); XCTAssertEqual(final.encoderResets, 0)
            XCTAssertEqual(final.contentWidth, 160); XCTAssertEqual(final.contentHeight, 320); XCTAssertNil(session.pull())
        }
    }

    func testHigherResolutionBothQuarterTurnsDownsampleFineDetailThroughIndependentDecode() throws {
        let cappedRect = CGRect(x: 232, y: 500, width: 736, height: 1600)
        for (width, height, rect) in [(800, 1600, largeRectangle), (1200, 2600, cappedRect)] {
            for nv12 in [false, true] {
                let worker = DispatchQueue(label: "capture-higher-resolution"), settled = expectation(description: "settled")
                let session = try CapturedVideoSession(generation: 1, worker: worker,
                    ended: { _ in XCTFail("Higher-resolution capture must remain encodable") }, settled: { settled.fulfill() })
                let decoder = ReceiverDecoder(), mailbox = PreviewMailbox()
                XCTAssertTrue(session.begin())
                defer { session.stop(); mailbox.close() }
                for (index, orientation) in [1, 6, 8, 1].enumerated() {
                    let buffer = try largeSource(nv12: nv12, captureOrientation: orientation,
                                                 width: width, height: height, contentRect: rect)
                    let points = CGRect(x: rect.minX / 2, y: rect.minY / 2, width: rect.width / 2, height: rect.height / 2)
                    let sample = try sampleBuffer(buffer, sample: [keys.contentRect: points.dictionaryRepresentation],
                        bufferValues: [keys.orientation: orientation, keys.scaleFactor: 2], propagate: index % 2 == 0)
                    let layout = CaptureImageLayout.sampleBuffer(sample, keys: keys)
                    session.offer(buffer, presentationTime: CMTime(value: Int64(index), timescale: 30), layout: layout)
                    worker.sync {}
                    _ = try decoder.decode(Array(XCTUnwrap(session.pull())), sequence: index, preview: mailbox)
                    let decoded = try XCTUnwrap(mailbox.take().0)
                    try verifyLarge(decoded, orientation: orientation, nv12: nv12)
                    if width == 800, !nv12, index < 3, let folder = ProcessInfo.processInfo.environment["CFMOTO_ORIENTATION_TEST_ARTIFACTS"] {
                        let directory = URL(fileURLWithPath: folder, isDirectory: true)
                        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                        try CIContext().writePNGRepresentation(of: CIImage(cvPixelBuffer: decoded),
                            to: directory.appendingPathComponent("synthetic-source-resolution-\(orientation).png"),
                            format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
                    }
                    let current = session.snapshot()
                    XCTAssertEqual(current.contentWidth, 736); XCTAssertEqual(current.contentHeight, 1600)
                    XCTAssertEqual(current.uprightWidth, orientation == 1 ? 736 : 1600)
                    XCTAssertEqual(current.uprightHeight, orientation == 1 ? 1600 : 736)
                    XCTAssertEqual(current.fitScale, orientation == 1 ? 0.24 : 0.5, accuracy: 0.00001)
                }
                session.stop(); wait(for: [settled], timeout: 5)
                let final = session.snapshot()
                XCTAssertEqual(final.orientationSummary, "1, 6, 8"); XCTAssertEqual(final.missingOrientation, 0)
                XCTAssertEqual(final.normalized, 4); XCTAssertEqual(final.encoded, 4); XCTAssertEqual(final.encoderResets, 0)
                session.offer(try source(), presentationTime: CMTime(value: 5, timescale: 30))
                worker.sync {}; XCTAssertEqual(session.snapshot(), final); XCTAssertNil(session.pull())
            }
        }
    }

    func testHigherResolutionBoundsMissingMetadataAndSameFormatOutput() throws {
        let bounds = CGRect(x: 0, y: 0, width: 800, height: 1600)
        XCTAssertEqual(try CaptureImageLayout().pixels(in: bounds), bounds)
        XCTAssertEqual(try CaptureImageLayout(contentRect: largeRectangle).pixels(in: bounds), largeRectangle)
        XCTAssertThrowsError(try CaptureImageLayout(contentRect: largeRectangle).pixels())
        for rect in [CGRect.zero, CGRect(x: -1, y: 0, width: 100, height: 100),
                     CGRect(x: 790, y: 1590, width: 20, height: 20)] {
            XCTAssertThrowsError(try CaptureImageLayout(contentRect: rect).pixels(in: bounds))
        }
        for nv12 in [false, true] {
            let normalizer = CaptureImageNormalizer(), buffer = try largeSource(nv12: nv12)
            defer { normalizer.close() }
            let output = try normalizer.normalize(buffer, layout: CaptureImageLayout())
            XCTAssertFalse(output === buffer)
            XCTAssertEqual(CVPixelBufferGetWidth(output), 800); XCTAssertEqual(CVPixelBufferGetHeight(output), 384)
            XCTAssertEqual(CVPixelBufferGetPixelFormatType(output), CVPixelBufferGetPixelFormatType(buffer))
        }
    }

    func testUnsupportedSourceBoundsAndLiveGeometryChangesAreTerminal() throws {
        let normalizer = CaptureImageNormalizer()
        defer { normalizer.close() }
        for (width, height) in [(3073, 800), (800, 3073), (2048, 2048), (1600, 2502)] {
            var buffer: CVPixelBuffer?
            XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
                [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer), kCVReturnSuccess)
            XCTAssertThrowsError(try normalizer.normalize(XCTUnwrap(buffer), layout: CaptureImageLayout()))
        }
        for reverse in [false, true] {
            let worker = DispatchQueue(label: "capture-geometry-change"), settled = expectation(description: "settled")
            let ended = expectation(description: "terminal")
            let session = try CapturedVideoSession(generation: 1, worker: worker, ended: {
                XCTAssertEqual($0, "Capture encoder stopped (invalid frame)"); ended.fulfill()
            }, settled: { settled.fulfill() })
            let small = try source(), large = try largeSource()
            XCTAssertTrue(session.begin())
            session.offer(reverse ? small : large, presentationTime: .zero)
            worker.sync {}; XCTAssertEqual(session.snapshot().queued, 1)
            session.offer(reverse ? large : small, presentationTime: CMTime(value: 1, timescale: 30))
            wait(for: [ended, settled], timeout: 5)
            XCTAssertEqual(session.snapshot().encoderResets, 0); XCTAssertEqual(session.snapshot().encoded, 1)
            XCTAssertNil(session.pull()); XCTAssertFalse(session.begin())
        }
    }

    func testHigherResolutionRenderPoolAndHeldStopRemainBounded() throws {
        let normalizer = CaptureImageNormalizer(), buffer = try largeSource()
        defer { normalizer.close() }
        let layout = CaptureImageLayout(orientation: 6, contentRect: largeRectangle)
        var first: CVPixelBuffer? = try normalizer.normalize(buffer, layout: layout)
        let second = try normalizer.normalize(buffer, layout: layout)
        XCTAssertNotNil(first); XCTAssertNotNil(second)
        XCTAssertThrowsError(try normalizer.normalize(buffer, layout: layout))
        first = nil; XCTAssertNotNil(try normalizer.normalize(buffer, layout: layout))
        let worker = DispatchQueue(label: "capture-large-held"), settled = expectation(description: "settled")
        worker.suspend()
        let session = try CapturedVideoSession(generation: 1, worker: worker,
            ended: { _ in XCTFail("Retired large input must not publish an error") }, settled: { settled.fulfill() })
        XCTAssertTrue(session.begin()); session.offer(buffer, presentationTime: .zero, layout: layout)
        session.stop(); worker.resume(); wait(for: [settled], timeout: 5)
        XCTAssertEqual(session.snapshot().normalized, 0); XCTAssertEqual(session.snapshot().uprightWidth, 0)
        XCTAssertEqual(session.snapshot().fitScale, 0); XCTAssertNil(session.pull())
    }

    func testHigherResolutionNV12RecoveryUsesFreshInputWithoutExtraReset() throws {
        let factory = RotationRecoveryFactory(), worker = DispatchQueue(label: "capture-large-recovery")
        let settled = expectation(description: "settled"), ended = expectation(description: "geometry change after recovery")
        let session = try CapturedVideoSession(generation: 1, worker: worker,
            ended: { XCTAssertEqual($0, "Capture encoder stopped (invalid frame)"); ended.fulfill() }, settled: { settled.fulfill() },
            makeEncoder: { try factory.make($0) })
        let mailbox = PreviewMailbox(), decoder = ReceiverDecoder()
        XCTAssertTrue(session.begin())
        session.offer(try largeSource(nv12: true, captureOrientation: 6), presentationTime: .zero,
            layout: CaptureImageLayout(orientation: 6, contentRect: largeRectangle))
        worker.sync {}; XCTAssertNil(session.pull()); XCTAssertEqual(session.snapshot().encoderResets, 1)
        session.offer(try largeSource(nv12: true, captureOrientation: 8), presentationTime: CMTime(value: 1, timescale: 30),
            layout: CaptureImageLayout(orientation: 8, contentRect: largeRectangle))
        worker.sync {}
        _ = try decoder.decode(Array(XCTUnwrap(session.pull())), sequence: 0, preview: mailbox)
        try verifyLarge(XCTUnwrap(mailbox.take().0), orientation: 8, nv12: true)
        XCTAssertEqual(factory.builds, 2); XCTAssertEqual(session.snapshot().encoderResets, 1)
        XCTAssertEqual(session.snapshot().fitScale, 0.5, accuracy: 0.00001)
        session.offer(try source(nv12: true), presentationTime: CMTime(value: 2, timescale: 30))
        wait(for: [ended, settled], timeout: 5)
        XCTAssertEqual(session.snapshot().encoderResets, 1); XCTAssertEqual(factory.builds, 2)
        XCTAssertNil(session.pull()); mailbox.close()
    }

    func testHigherResolutionChromaticNV12KeepsKnownColorsAndFineDetail() throws {
        let worker = DispatchQueue(label: "capture-large-chromatic"), settled = expectation(description: "settled")
        let session = try CapturedVideoSession(generation: 1, worker: worker,
            ended: { _ in XCTFail("Chromatic larger input must survive") }, settled: { settled.fulfill() })
        let mailbox = PreviewMailbox(), decoder = ReceiverDecoder(), context = CIContext()
        XCTAssertTrue(session.begin())
        defer { session.stop(); mailbox.close() }
        for (index, orientation) in [6, 8, 1].enumerated() {
            let buffer = try largeSource(nv12: true, captureOrientation: orientation)
            CVBufferSetAttachments(buffer, [kCVImageBufferColorPrimariesKey: kCVImageBufferColorPrimaries_ITU_R_709_2,
                kCVImageBufferTransferFunctionKey: kCVImageBufferTransferFunction_sRGB,
                kCVImageBufferYCbCrMatrixKey: kCVImageBufferYCbCrMatrix_ITU_R_709_2] as CFDictionary, .shouldPropagate)
            context.render(CIImage(cvPixelBuffer: try largeSource(captureOrientation: orientation)), to: buffer,
                bounds: CGRect(x: 0, y: 0, width: 800, height: 1600), colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
            let sample = try sampleBuffer(buffer, bufferValues: [keys.orientation: orientation,
                keys.contentRect: largeRectangle.dictionaryRepresentation, keys.scaleFactor: 1])
            session.offer(buffer, presentationTime: CMTime(value: Int64(index), timescale: 30),
                layout: CaptureImageLayout.sampleBuffer(sample, keys: keys))
            worker.sync {}
            _ = try decoder.decode(Array(XCTUnwrap(session.pull())), sequence: index, preview: mailbox)
            try verifyLarge(XCTUnwrap(mailbox.take().0), orientation: orientation, nv12: false)
        }
        session.stop(); wait(for: [settled], timeout: 5)
        XCTAssertEqual(session.snapshot().encoderResets, 0)
    }

    func testDashboardRotatedFramesStaticPullRestartAndStop() throws {
        for nv12 in [true, false] {
            let frames = DashboardFrames()
            let encoder = try DashboardVideoEncoder(frames: frames, width: 800, height: 400, fps: 30)
            defer { encoder.close() }
            XCTAssertNil(try encoder.pull(sequence: 0, generation: 1, keyframe: true))
            var decoder = ReceiverDecoder()
            for (index, orientation) in [6, 8, 1, 6].enumerated() {
                let buffer = try largeSource(nv12: nv12, captureOrientation: orientation)
                let layout = CaptureImageLayout(orientation: orientation, contentRect: largeRectangle)
                frames.offer(buffer, time: CMTime(value: Int64(index), timescale: 30), layout: layout)
                let restart = index == 0 || index == 3
                let frame = try XCTUnwrap(encoder.pull(sequence: UInt64(index), generation: restart && index > 0 ? 2 : 1,
                                                       keyframe: restart))
                if restart {
                    XCTAssertTrue(frame.isKeyframe)
                    decoder = ReceiverDecoder()
                }
                let image = try decoder.decode(Array(frame.bytes), sequence: index)
                XCTAssertEqual(image.width, 800)
                XCTAssertEqual(image.height, 400)
                if orientation == 1 {
                    XCTAssertTrue(image.colors[0].allSatisfy { $0 < 20 })
                } else {
                    for (actual, expected) in zip(image.colors[0], nv12 ? Array(repeating: gray[0], count: 3) : colors[0]) {
                        XCTAssertLessThan(abs(actual - expected), 36)
                    }
                }
            }
            let repeatFrame = try XCTUnwrap(encoder.pull(sequence: 4, generation: 2, keyframe: false))
            XCTAssertEqual(frames.statistics.captured, 4)
            XCTAssertEqual(frames.statistics.replaced, 0)
            for tick in [5, 6, 6] {
                frames.offer(try source(), time: CMTime(value: Int64(tick), timescale: 30), layout: CaptureImageLayout())
            }
            XCTAssertEqual(frames.statistics.captured, 6)
            XCTAssertEqual(frames.statistics.replaced, 1)
            XCTAssertEqual(try decoder.decode(Array(repeatFrame.bytes), sequence: 4).height, 400)
            let cancelled = expectation(description: "single cancellation")
            frames.onStop { cancelled.fulfill() }
            frames.stop(); frames.stop()
            wait(for: [cancelled], timeout: 1)
            frames.offer(try source(), time: CMTime(value: 6, timescale: 30), layout: CaptureImageLayout())
            XCTAssertFalse(frames.hasFrame)
            XCTAssertNil(try encoder.pull(sequence: 5, generation: 2, keyframe: false))
        }
    }

    func testSampleAndBufferAttachmentLocationsAndMixedKeysResolveWithoutGuessing() throws {
        let buffer = try source()
        let values: [String: Any] = [keys.orientation: 6, keys.contentRect: rectangle.dictionaryRepresentation, keys.scaleFactor: 1]
        for (sample, attached, expected) in [(values, [:], CaptureOrientationSource.sample),
                                            ([:], values, .buffer), (values, values, .both)] {
            let layout = CaptureImageLayout.sampleBuffer(try sampleBuffer(buffer, sample: sample, bufferValues: attached), keys: keys)
            XCTAssertEqual(layout.orientationSource, expected)
            XCTAssertEqual(layout.orientation, 6); XCTAssertEqual(try layout.pixels(), rectangle)
        }
        let points = CGRect(x: 150, y: 12, width: 80, height: 160)
        let mixed = CaptureImageLayout.sampleBuffer(try sampleBuffer(buffer,
            sample: [keys.contentRect: points.dictionaryRepresentation], bufferValues: [keys.orientation: 8, keys.scaleFactor: 2]), keys: keys)
        XCTAssertEqual(mixed.orientationSource, .buffer); XCTAssertEqual(try mixed.pixels(), rectangle)
        let absent = CaptureImageLayout.sampleBuffer(try sampleBuffer(buffer), keys: keys)
        XCTAssertEqual(absent.orientationSource, .missing); XCTAssertNil(absent.orientation)
        XCTAssertEqual(try absent.pixels(), CGRect(x: 0, y: 0, width: 800, height: 384))
    }

    func testConflictingAndMalformedMetadataAtEitherAttachmentLevelAreRejected() throws {
        let buffer = try source(), normalizer = CaptureImageNormalizer()
        defer { normalizer.close() }
        let conflict = CaptureImageLayout.sampleBuffer(try sampleBuffer(buffer,
            sample: [keys.orientation: 1], bufferValues: [keys.orientation: 6]), keys: keys)
        XCTAssertEqual(conflict.orientationSource, .conflicting)
        XCTAssertThrowsError(try normalizer.normalize(buffer, layout: conflict))
        let valid: [String: Any] = [keys.orientation: 6, keys.contentRect: rectangle.dictionaryRepresentation, keys.scaleFactor: 1]
        for bad in [[keys.orientation: "6"], [keys.contentRect: "invalid"], [keys.scaleFactor: "1"],
                    [keys.contentRect: CGRect(x: 0, y: 0, width: 400, height: 384).dictionaryRepresentation], [keys.scaleFactor: 2]] as [[String: Any]] {
            for reverse in [false, true] {
                let sample = try sampleBuffer(buffer, sample: reverse ? bad : valid, bufferValues: reverse ? valid : bad)
                XCTAssertThrowsError(try normalizer.normalize(buffer, layout: CaptureImageLayout.sampleBuffer(sample, keys: keys)))
            }
        }
    }

    func testMissingOrientationDiagnosticsPersistAfterStopButDoNotEnterNewSession() throws {
        let buffer = try source()
        for frames in [4, 0] {
            let worker = DispatchQueue(label: "capture-layout-missing"), settled = expectation(description: "settled")
            let session = try CapturedVideoSession(generation: 1, worker: worker, ended: { _ in XCTFail("Missing metadata retains default") },
                                                  settled: { settled.fulfill() })
            XCTAssertTrue(session.begin())
            for index in 0..<frames {
                let layout = CaptureImageLayout.sampleBuffer(try sampleBuffer(buffer), keys: keys)
                session.offer(buffer, presentationTime: CMTime(value: Int64(index), timescale: 30), layout: layout)
                worker.sync {}
            }
            session.stop(); wait(for: [settled], timeout: 5)
            let stopped = session.snapshot()
            XCTAssertEqual(stopped.missingOrientation, UInt64(frames)); XCTAssertEqual(stopped.orientationSummary, "None")
            XCTAssertEqual(stopped.orientationSource, .missing); XCTAssertEqual(stopped.normalized, 0)
            XCTAssertEqual(stopped.uprightWidth, frames == 0 ? 0 : 800)
            XCTAssertEqual(stopped.uprightHeight, frames == 0 ? 0 : 384)
            XCTAssertEqual(stopped.fitScale, frames == 0 ? 0 : 1)
            session.offer(buffer, presentationTime: CMTime(value: 5, timescale: 30), layout: CaptureImageLayout(orientation: 6))
            worker.sync {}; XCTAssertEqual(session.snapshot(), stopped)
        }
    }

    func testConflictingAttachmentLevelsAreVisibleAndPurgePendingOutput() throws {
        let worker = DispatchQueue(label: "capture-layout-conflict"), buffer = try source()
        let settled = expectation(description: "settled"), ended = expectation(description: "terminal")
        let session = try CapturedVideoSession(generation: 1, worker: worker, ended: {
            XCTAssertEqual($0, "Capture encoder stopped (invalid frame)"); ended.fulfill()
        }, settled: { settled.fulfill() })
        XCTAssertTrue(session.begin())
        session.offer(buffer, presentationTime: .zero, layout: CaptureImageLayout(orientation: 6, contentRect: rectangle))
        worker.sync {}; XCTAssertEqual(session.snapshot().queued, 1)
        let conflict = CaptureImageLayout.sampleBuffer(try sampleBuffer(buffer,
            sample: [keys.orientation: 1], bufferValues: [keys.orientation: 6]), keys: keys)
        session.offer(buffer, presentationTime: CMTime(value: 1, timescale: 30), layout: conflict)
        wait(for: [ended, settled], timeout: 5)
        XCTAssertEqual(session.snapshot().orientationSource, .conflicting)
        XCTAssertEqual(session.snapshot().orientationSummary, "6"); XCTAssertEqual(session.snapshot().normalized, 1)
        XCTAssertEqual(session.snapshot().encoderResets, 0); XCTAssertNil(session.pull()); XCTAssertFalse(session.begin())
    }

    func testAbsentMetadataPreservesLegacyPixelsAndInvalidLayoutsAreRejected() throws {
        let normalizer = CaptureImageNormalizer()
        defer { normalizer.close() }
        let buffer = try source()
        XCTAssertTrue(try normalizer.normalize(buffer, layout: CaptureImageLayout()) === buffer)
        for orientation in [0, 9, -1, Int.max] {
            XCTAssertThrowsError(try normalizer.normalize(buffer, layout: CaptureImageLayout(orientation: orientation)))
        }
        let invalid = [CGRect.zero, CGRect(x: -1, y: 0, width: 100, height: 100),
                       CGRect(x: 750, y: 0, width: 100, height: 100), CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 100)]
        for rect in invalid { XCTAssertThrowsError(try CaptureImageLayout(contentRect: rect).pixels()) }
        for scale in [0.0, -1.0, 5.0, Double.nan] {
            XCTAssertThrowsError(try CaptureImageLayout(contentRect: rectangle, scaleFactor: scale).pixels())
        }
    }

    func testRenderedSurfacePoolIsBoundedAndReleasesOwners() throws {
        let normalizer = CaptureImageNormalizer(), buffer = try source()
        let layout = CaptureImageLayout(orientation: 6, contentRect: rectangle)
        var first: CVPixelBuffer? = try normalizer.normalize(buffer, layout: layout)
        XCTAssertNotNil(first)
        let second = try normalizer.normalize(buffer, layout: layout)
        XCTAssertThrowsError(try normalizer.normalize(buffer, layout: layout))
        first = nil
        let third = try normalizer.normalize(buffer, layout: layout)
        try verify(second, orientation: 6); try verify(third, orientation: 6)
        normalizer.close()
    }

    func testHeldWorkerKeepsLayoutWithItsSingleAdmittedFrameAndStopRetiresIt() throws {
        for stopBeforeWork in [false, true] {
            let worker = DispatchQueue(label: "capture-orientation-held")
            worker.suspend()
            let settled = expectation(description: "settled")
            let session = try CapturedVideoSession(generation: 1, worker: worker,
                ended: { _ in XCTFail("Late rotation must not report an error") }, settled: { settled.fulfill() })
            let buffer = try source()
            XCTAssertTrue(session.begin())
            session.offer(buffer, presentationTime: .zero, layout: CaptureImageLayout(orientation: 6, contentRect: rectangle))
            session.offer(buffer, presentationTime: CMTime(value: 1, timescale: 30), layout: CaptureImageLayout(orientation: 8, contentRect: rectangle))
            XCTAssertEqual(session.snapshot().dropped, 1)
            if stopBeforeWork { session.stop() }
            worker.resume(); worker.sync {}
            if !stopBeforeWork {
                let mailbox = PreviewMailbox(), decoder = ReceiverDecoder()
                _ = try decoder.decode(Array(XCTUnwrap(session.pull())), sequence: 0, preview: mailbox)
                try verify(XCTUnwrap(mailbox.take().0), orientation: 6)
                mailbox.close(); session.stop()
            }
            wait(for: [settled], timeout: 5)
            XCTAssertEqual(session.snapshot().encoded, stopBeforeWork ? 0 : 1); XCTAssertNil(session.pull())
            XCTAssertEqual(session.snapshot().normalized, stopBeforeWork ? 0 : 1)
            XCTAssertEqual(session.snapshot().orientationSummary, stopBeforeWork ? "None" : "6")
        }
    }

    func testNormalizedNV12RecoveryUsesFreshFrameAndPreservesSingleResetBudget() throws {
        let factory = RotationRecoveryFactory(), worker = DispatchQueue(label: "capture-orientation-recovery")
        let settled = expectation(description: "settled")
        let session = try CapturedVideoSession(generation: 1, worker: worker,
            ended: { _ in XCTFail("Eligible recovery must survive normalized pixels") }, settled: { settled.fulfill() },
            makeEncoder: { try factory.make($0) })
        let buffer = try source(nv12: true), mailbox = PreviewMailbox(), decoder = ReceiverDecoder()
        XCTAssertTrue(session.begin())
        session.offer(buffer, presentationTime: .zero, layout: CaptureImageLayout(orientation: 6, contentRect: rectangle))
        worker.sync {}
        XCTAssertNil(session.pull()); XCTAssertEqual(session.snapshot().encoderResets, 1)
        session.offer(buffer, presentationTime: CMTime(value: 1, timescale: 30),
            layout: CaptureImageLayout(orientation: 8, contentRect: rectangle))
        worker.sync {}
        _ = try decoder.decode(Array(XCTUnwrap(session.pull())), sequence: 0, preview: mailbox)
        try verify(XCTUnwrap(mailbox.take().0), orientation: 8, nv12: true, tolerance: 25)
        XCTAssertEqual(factory.builds, 2); XCTAssertEqual(session.snapshot().encoded, 1)
        XCTAssertEqual(session.snapshot().encoderResetOperation, .submit)
        session.stop(); mailbox.close(); wait(for: [settled], timeout: 5)
    }

    func testInvalidLayoutStopsAndPurgesWithoutUsingEncoderRecovery() throws {
        let worker = DispatchQueue(label: "capture-orientation-invalid")
        let settled = expectation(description: "settled"), ended = expectation(description: "invalid frame")
        let session = try CapturedVideoSession(generation: 1, worker: worker, ended: {
            XCTAssertEqual($0, "Capture encoder stopped (invalid frame)"); ended.fulfill()
        }, settled: { settled.fulfill() })
        let buffer = try source()
        XCTAssertTrue(session.begin())
        session.offer(buffer, presentationTime: .zero, layout: CaptureImageLayout(orientation: 6, contentRect: rectangle))
        worker.sync {}
        XCTAssertEqual(session.snapshot().queued, 1)
        session.offer(buffer, presentationTime: CMTime(value: 1, timescale: 30),
            layout: CaptureImageLayout.attachments(orientation: nil, contentRect: "malformed", scaleFactor: nil))
        wait(for: [ended, settled], timeout: 5)
        XCTAssertNil(session.pull()); XCTAssertEqual(session.snapshot().encoderResets, 0); XCTAssertFalse(session.begin())
    }
}
