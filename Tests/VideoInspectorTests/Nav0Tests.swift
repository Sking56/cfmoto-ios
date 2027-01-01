import CoreVideo
import XCTest
@testable import VideoInspector

final class Nav0Tests: XCTestCase {
    private func card(counter: UInt32, checksum: UInt32, sync: [UInt8] = [1, 0, 1, 0],
                      dark: UInt8 = 0, light: UInt8 = 255, ambiguousCell: Int? = nil) throws -> CVPixelBuffer {
        var output: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 800, 400, kCVPixelFormatType_32BGRA,
                                            nil, &output), kCVReturnSuccess)
        let buffer = try XCTUnwrap(output)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(buffer, []), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let counterBits = (0..<32).reversed().map { UInt8((counter >> $0) & 1) }
        let checkBits = (0..<4).reversed().map { UInt8((checksum >> $0) & 1) }
        let bits = sync + counterBits + checkBits
        for y in 356..<388 {
            let row = base.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self)
            for (cell, bit) in bits.enumerated() {
                let value: UInt8 = cell == ambiguousCell ? 128 : (bit == 1 ? light : dark)
                for x in (40 + cell * 18)..<(40 + (cell + 1) * 18) {
                    row[x * 4] = value; row[x * 4 + 1] = value
                    row[x * 4 + 2] = value; row[x * 4 + 3] = 255
                }
            }
        }
        return buffer
    }

    func testCounterAndCompressionTolerance() throws {
        XCTAssertEqual(try inspectNavCounter(card(counter: 1, checksum: 1)), 1)
        XCTAssertEqual(try inspectNavCounter(card(counter: 0x12345678, checksum: 8, dark: 45, light: 210)), 0x12345678)
        XCTAssertEqual(try inspectNavCounter(card(counter: .max, checksum: 0)), .max)
    }

    func testRejectsBadSyncChecksumAndAmbiguousCells() throws {
        XCTAssertThrowsError(try inspectNavCounter(card(counter: 1, checksum: 1, sync: [1, 1, 1, 0])))
        XCTAssertThrowsError(try inspectNavCounter(card(counter: 1, checksum: 0)))
        XCTAssertThrowsError(try inspectNavCounter(card(counter: 0, checksum: 0)))
        XCTAssertThrowsError(try inspectNavCounter(card(counter: 1, checksum: 1, ambiguousCell: 12)))
    }

    func testRejectsWrongGeometry() throws {
        var output: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 800, 384, kCVPixelFormatType_32BGRA,
                                            nil, &output), kCVReturnSuccess)
        XCTAssertThrowsError(try inspectNavCounter(XCTUnwrap(output)))
    }
}
