import CoreVideo
import XCTest
@testable import VideoInspector

final class Nav4Tests: XCTestCase {
    private func buffer(_ height: Int) throws -> CVPixelBuffer {
        var result: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 800, height, kCVPixelFormatType_32BGRA,
                                            nil, &result), kCVReturnSuccess)
        let buffer = try XCTUnwrap(result)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(buffer, []), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<height {
            let row = base.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self)
            for x in 0..<800 {
                let level = UInt8((y / 25 * 32 + x / 25) % 251)
                for c in 0..<3 { row[x * 4 + c] = level }
                row[x * 4 + 3] = 255
            }
        }
        return buffer
    }

    func testUnmarkedGridPreservesOrientationAndLuma() throws {
        let image = try buffer(400)
        let result = try inspect(image, nav4: true)
        XCTAssertEqual(result.nav4, (0..<512).map { $0 % 251 })
        XCTAssertNil(try inspect(image).nav4)
        XCTAssertThrowsError(try inspectNavCounter(image))
    }

    func testRejectsMirroringSize() throws {
        let image = try buffer(384)
        XCTAssertThrowsError(try inspect(image, nav4: true))
    }
}
