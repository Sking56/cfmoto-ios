import CoreVideo
import Nav0Kit
import XCTest

final class RendererTests: XCTestCase {
    private struct Pixels {
        let bytes: [UInt8]
        let stride: Int

        func pixel(_ x: Int, _ y: Int) -> ArraySlice<UInt8> {
            let offset = y * stride + x * 4
            return bytes[offset..<(offset + 4)]
        }
    }

    private func pixels(counter: UInt32, progress: Int) throws -> Pixels {
        let buffer = try NavigationCardRenderer().render(counter: counter, progress: progress)
        XCTAssertEqual(CVPixelBufferGetWidth(buffer), 800)
        XCTAssertEqual(CVPixelBufferGetHeight(buffer), 400)
        XCTAssertEqual(CVPixelBufferGetPixelFormatType(buffer), kCVPixelFormatType_32BGRA)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(buffer, .readOnly), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let bytes = Array(UnsafeRawBufferPointer(start: base, count: stride * 400))
        return Pixels(bytes: bytes, stride: stride)
    }

    func testMarkerGeometryAndBitOrder() throws {
        // Independent known vectors include the sync word and XOR checksum.
        let vectors: [(UInt32, String)] = [
            (1, "1010" + String(repeating: "0", count: 31) + "1" + "0001"),
            (0x12345678, "1010" + "00010010001101000101011001111000" + "1000"),
            (UInt32.max, "1010" + String(repeating: "1", count: 32) + "0000")
        ]
        for (counter, expected) in vectors {
            let image = try pixels(counter: counter, progress: 0)
            let bits = Array(expected)
            XCTAssertEqual(bits.count, 40)
            for cell in 0..<40 {
                let value: UInt8 = bits[cell] == "1" ? 255 : 0
                for y in 356..<388 {
                    for x in (40 + cell * 18)..<(40 + (cell + 1) * 18) {
                        let pixel = image.pixel(x, y)
                        if !pixel.elementsEqual([value, value, value, 255]) {
                            XCTFail("Incorrect marker at (\(x), \(y)), cell \(cell)")
                            return
                        }
                    }
                }
            }
        }
    }

    func testArtworkIsUprightOpaqueAndChangesWithProgress() throws {
        let first = try pixels(counter: 1, progress: 0)
        let next = try pixels(counter: 2, progress: 0)
        let turn = try pixels(counter: 1, progress: 120)
        let negative = try pixels(counter: 1, progress: -10)

        // Teal header at the top and dark margin at its vertically flipped location.
        let header = Array(first.pixel(26, 30))
        let bottom = Array(first.pixel(26, 369))
        XCTAssertGreaterThan(header[1], header[2])
        XCTAssertGreaterThan(header[1], bottom[1])
        for y in 0..<400 {
            for x in 0..<800 {
                if first.pixel(x, y).last != 255 {
                    XCTFail("Non-opaque pixel at (\(x), \(y))")
                    return
                }
            }
        }
        // Progress changes the maneuver artwork above the marker.
        XCTAssertFalse(first.pixel(70, 199).elementsEqual(turn.pixel(70, 199)))
        XCTAssertTrue(first.pixel(70, 199).elementsEqual(negative.pixel(70, 199)))
        // A new render counter changes the marker independently of the maneuver.
        XCTAssertFalse(first.pixel(40 + 35 * 18 + 9, 372).elementsEqual(next.pixel(40 + 35 * 18 + 9, 372)))
        XCTAssertTrue(first.pixel(200, 200).elementsEqual(next.pixel(200, 200)))
    }
}
