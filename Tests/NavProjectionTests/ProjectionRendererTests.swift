import CoreVideo
import Foundation
import NavManeuvers
import NavProjection
import XCTest

final class ProjectionRendererTests: XCTestCase {
    private struct Pixels {
        let bytes: [UInt8]
        let stride: Int

        func pixel(_ x: Int, _ y: Int) -> ArraySlice<UInt8> {
            let offset = y * stride + x * 4
            return bytes[offset..<(offset + 4)]
        }
    }

    private func pixels(counter: UInt32, kind: TurnKind = .left) throws -> Pixels {
        let card = DashboardCard(
            maneuver: Maneuver(kind: kind, road: "Main Street", instruction: "Turn onto Main Street"),
            progress: RideProgress(status: .tracking, stepIndex: 1, distanceToTurn: 120,
                                   remaining: 4200, secondsRemaining: 600, speed: 10),
            arrival: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let buffer = try ProjectionRenderer().render(card, counter: counter)
        XCTAssertEqual(CVPixelBufferGetWidth(buffer), 800)
        XCTAssertEqual(CVPixelBufferGetHeight(buffer), 400)
        XCTAssertEqual(CVPixelBufferGetPixelFormatType(buffer), kCVPixelFormatType_32BGRA)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(buffer, .readOnly), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        return Pixels(bytes: Array(UnsafeRawBufferPointer(start: base, count: stride * 400)), stride: stride)
    }

    func testMarkerGeometryAndBitOrder() throws {
        let vectors: [(UInt32, String)] = [
            (1, "1010" + String(repeating: "0", count: 31) + "1" + "0001"),
            (0x12345678, "1010" + "00010010001101000101011001111000" + "1000"),
            (.max, "1010" + String(repeating: "1", count: 32) + "0000")
        ]
        for (counter, expected) in vectors {
            let image = try pixels(counter: counter)
            let bits = Array(expected)
            for cell in 0..<40 {
                let value: UInt8 = bits[cell] == "1" ? 255 : 0
                for y in 356..<388 {
                    for x in (40 + cell * 18)..<(40 + (cell + 1) * 18) {
                        if !image.pixel(x, y).elementsEqual([value, value, value, 255]) {
                            XCTFail("Incorrect marker at (\(x), \(y)), cell \(cell)")
                            return
                        }
                    }
                }
            }
        }
    }

    func testArtworkIsUprightOpaqueAndIndependentOfMarker() throws {
        let image = try pixels(counter: 1)
        let next = try pixels(counter: 2)
        let right = try pixels(counter: 1, kind: .right)
        // The card's mint header accent is near the top, above the marker.
        let header = Array(image.pixel(73, 26))
        XCTAssertGreaterThan(header[1], header[2])
        XCTAssertGreaterThan(header[1], image.pixel(73, 329).dropFirst().first!)
        var changedArtwork = false
        for y in 0..<350 {
            for x in 0..<800 {
                let pixel = image.pixel(x, y)
                if pixel.last != 255 {
                    XCTFail("Non-opaque pixel at (\(x), \(y))")
                    return
                }
                if !pixel.elementsEqual(next.pixel(x, y)) {
                    XCTFail("Counter changed artwork at (\(x), \(y))")
                    return
                }
                if !pixel.elementsEqual(right.pixel(x, y)) { changedArtwork = true }
            }
        }
        XCTAssertTrue(changedArtwork)
    }
}
