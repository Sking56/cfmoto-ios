import AppKit
import CoreVideo
import XCTest
@testable import VideoInspector

final class PreviewTests: XCTestCase {
    private func frame(_ value: UInt8) throws -> CVPixelBuffer {
        var output: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault, 800, 384, kCVPixelFormatType_32BGRA,
                                        [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &output)
        let buffer = try XCTUnwrap(output)
        XCTAssertEqual(status, kCVReturnSuccess)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(buffer, []), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<384 {
            let row = base.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self)
            for x in 0..<800 {
                row[x * 4] = value; row[x * 4 + 1] = 0; row[x * 4 + 2] = y < 192 ? 220 : 0; row[x * 4 + 3] = 255
                if y >= 288, y < 320, x >= Int(value) * 8, x < Int(value) * 8 + 30 {
                    row[x * 4] = 255; row[x * 4 + 1] = 255; row[x * 4 + 2] = 255
                }
            }
        }
        return buffer
    }

    func testMailboxReplacesHistoryAndRejectsLateFrames() throws {
        let mailbox = PreviewMailbox()
        let first = try frame(10), last = try frame(20)
        for _ in 0..<100 { mailbox.offer(first) }
        mailbox.offer(last)
        XCTAssertTrue(mailbox.take().0 === last)
        XCTAssertNil(mailbox.take().0)
        mailbox.close(); mailbox.offer(first); mailbox.finish(0)
        XCTAssertNil(mailbox.take().0); XCTAssertNil(mailbox.take().1)
    }

    func testCompletionIsTerminalAndFailurePurges() throws {
        let mailbox = PreviewMailbox()
        mailbox.offer(try frame(10)); mailbox.finish(1); mailbox.finish(0); mailbox.offer(try frame(20))
        let update = mailbox.take()
        XCTAssertNil(update.0); XCTAssertEqual(update.1, 1)
    }

    @MainActor
    func testNativeImageKeepsGeometryAndClears() async throws {
        _ = NSApplication.shared
        let view = PreviewImageView()
        try view.show(frame(10))
        XCTAssertEqual(view.image?.size, NSSize(width: 800, height: 384))
        XCTAssertEqual(view.imageScaling, .scaleProportionallyUpOrDown)
        let image = try XCTUnwrap(view.image?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertEqual(image.width, 800); XCTAssertEqual(image.height, 384)
        view.clear(); XCTAssertNil(view.image)
    }

    @MainActor
    func testWindowCloseClearsPendingAndDisplayedImagesOnce() async throws {
        let mailbox = PreviewMailbox()
        var endings: [Int32] = []
        let preview = LivePreview(mailbox: mailbox) { endings.append($0) }
        preview.start(visible: false)
        mailbox.offer(try frame(10)); preview.refresh()
        XCTAssertNotNil(preview.canvas.image)
        mailbox.offer(try frame(20))
        preview.window?.performClose(nil)
        preview.refresh(); preview.shutdown(0)
        XCTAssertEqual(endings, [2]); XCTAssertNil(preview.canvas.image); XCTAssertNil(preview.window)
        XCTAssertNil(mailbox.take().0)
    }

    @MainActor
    func testFiniteCompletionClearsWindow() async throws {
        let mailbox = PreviewMailbox()
        var endings: [Int32] = []
        let preview = LivePreview(mailbox: mailbox) { endings.append($0) }
        preview.start(visible: false)
        mailbox.offer(try frame(10)); preview.refresh(); mailbox.finish(0); preview.refresh()
        XCTAssertEqual(endings, [0]); XCTAssertNil(preview.canvas.image); XCTAssertNil(preview.window)
    }

    @MainActor
    func testRenderingIsUprightMovingAndLetterboxedAtThreeSizes() async throws {
        _ = NSApplication.shared
        let view = PreviewImageView()
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view
        defer { window.orderOut(nil) }
        for size in [NSSize(width: 800, height: 384), NSSize(width: 400, height: 600), NSSize(width: 1200, height: 400)] {
            window.setContentSize(size)
            view.layoutSubtreeIfNeeded()
            let scale = min(size.width / 800, size.height / 384)
            let left = (size.width - 800 * scale) / 2, top = (size.height - 384 * scale) / 2
            func rendered() throws -> NSBitmapImageRep {
                let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: bitmap)
                return bitmap
            }
            func sourceColor(_ bitmap: NSBitmapImageRep, _ x: Double, _ y: Double) throws -> NSColor {
                let pixelX = Int((left + x * scale) * Double(bitmap.pixelsWide) / size.width)
                let pixelY = Int((top + y * scale) * Double(bitmap.pixelsHigh) / size.height)
                return try XCTUnwrap(bitmap.colorAt(x: pixelX, y: pixelY)?.usingColorSpace(.deviceRGB))
            }
            try view.show(frame(10))
            let first = try rendered()
            XCTAssertGreaterThan(try sourceColor(first, 400, 96).redComponent, 0.7)
            XCTAssertLessThan(try sourceColor(first, 400, 240).redComponent, 0.1)
            XCTAssertGreaterThan(try sourceColor(first, 95, 304).greenComponent, 0.8)
            try view.show(frame(30))
            let second = try rendered()
            XCTAssertLessThan(try sourceColor(second, 95, 304).greenComponent, 0.1)
            XCTAssertGreaterThan(try sourceColor(second, 255, 304).greenComponent, 0.8)
            if size.width != 800 {
                let corner = try XCTUnwrap(second.colorAt(x: 0, y: 0)?.usingColorSpace(.deviceRGB))
                XCTAssertLessThan(max(corner.redComponent, corner.greenComponent, corner.blueComponent), 0.05)
            }
            // Only invented frames from this test can reach this optional evidence export.
            if let folder = ProcessInfo.processInfo.environment["CFMOTO_PREVIEW_TEST_ARTIFACTS"] {
                let directory = URL(fileURLWithPath: folder, isDirectory: true)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let png = try XCTUnwrap(second.representation(using: .png, properties: [:]))
                try png.write(to: directory.appendingPathComponent("synthetic-\(Int(size.width))x\(Int(size.height)).png"))
            }
            view.clear()
            let cleared = try rendered()
            XCTAssertLessThan(try sourceColor(cleared, 400, 96).redComponent, 0.05)
        }
    }
}
