import CoreVideo
import Foundation
import NavGeometry
import NavPlanning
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
        return try pixels(buffer: buffer)
    }

    private func pixels(buffer: CVPixelBuffer) throws -> Pixels {
        XCTAssertEqual(CVPixelBufferGetWidth(buffer), 800)
        XCTAssertEqual(CVPixelBufferGetHeight(buffer), 400)
        XCTAssertEqual(CVPixelBufferGetPixelFormatType(buffer), kCVPixelFormatType_32BGRA)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(buffer, .readOnly), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        return Pixels(bytes: Array(UnsafeRawBufferPointer(start: base, count: stride * 400)), stride: stride)
    }

    private func trackingSession() throws -> (GeometrySession, Date) {
        let a = try RouteCoordinate(latitude: 0, longitude: 0)
        let b = try RouteCoordinate(latitude: 0, longitude: 0.001)
        let c = try RouteCoordinate(latitude: 0.001, longitude: 0.001)
        let route = try RouteModel(name: "Corner", coordinates: [a, b, c], steps: [
            RouteStep(instruction: "Depart", notice: nil, distance: 111, coordinates: [a, b]),
            RouteStep(instruction: "Turn left onto Demo Road", notice: nil, distance: 111, coordinates: [b, c]),
            RouteStep(instruction: "Arrive at destination", notice: nil, distance: 0, coordinates: [c])
        ], totalDistance: 222, expectedTravelTime: 22)
        var session = try GeometrySession(route: route)
        let time = Date(timeIntervalSince1970: 1_700_000_000)
        let point = try RouteCoordinate(latitude: 0, longitude: 0.0006)
        session.receive(RideFix(coordinate: point, timestamp: time, accuracy: 5, speed: 12),
                        course: 90, now: time)
        return (session, time)
    }

    private func artworkDiffers(_ lhs: Pixels, _ rhs: Pixels) -> Bool {
        for y in 0..<350 {
            for x in 0..<800 where !lhs.pixel(x, y).elementsEqual(rhs.pixel(x, y)) {
                return true
            }
        }
        return false
    }

    private func assertMarker(_ image: Pixels, matches reference: Pixels) {
        for y in 356..<388 {
            for x in 40..<760 where !image.pixel(x, y).elementsEqual(reference.pixel(x, y)) {
                XCTFail("Marker changed at (\(x), \(y))")
                return
            }
        }
    }

    func testTrackingFrameDrawsRouteAndPreservesMarker() throws {
        var (session, time) = try trackingSession()
        let frame = session.frame(at: time)
        XCTAssertEqual(frame.card.progress.status, .tracking)
        XCTAssertGreaterThan(frame.ahead.count, 1)
        let renderer = ProjectionRenderer()
        let image = try pixels(buffer: renderer.render(frame, counter: 0x12345678))
        let card = try pixels(buffer: renderer.render(frame.card, counter: 0x12345678))
        XCTAssertTrue(artworkDiffers(image, card), "Tracking geometry should appear in the artwork")
        assertMarker(image, matches: card)

        let withoutRoute = GeometryFrame(card: frame.card, history: [], ahead: [],
                                         metersPerPixel: frame.metersPerPixel, heading: frame.heading, turn: nil)
        let empty = try pixels(buffer: renderer.render(withoutRoute, counter: 0x12345678))
        XCTAssertTrue(artworkDiffers(image, empty), "Route geometry should affect the rendered pixels")
        let next = try pixels(buffer: renderer.render(frame, counter: 1))
        XCTAssertFalse(artworkDiffers(image, next))
        assertMarker(next, matches: try pixels(buffer: renderer.render(frame.card, counter: 1)))
    }

    func testStaleFrameFallsBackToCard() throws {
        var (session, time) = try trackingSession()
        let frame = session.frame(at: time.addingTimeInterval(19))
        XCTAssertEqual(frame.card.progress.status, .uncertain)
        XCTAssertTrue(frame.ahead.isEmpty && frame.history.isEmpty)
        let renderer = ProjectionRenderer()
        let image = try pixels(buffer: renderer.render(frame, counter: 7))
        let card = try pixels(buffer: renderer.render(frame.card, counter: 7))
        XCTAssertFalse(artworkDiffers(image, card))
        assertMarker(image, matches: card)
    }

    func testDashboardArtworkHasNoMarkerStrip() throws {
        var (session, time) = try trackingSession()
        let frame = session.frame(at: time)
        let image = try pixels(buffer: ProjectionRenderer().renderDashboard(frame))
        let marked = try pixels(buffer: ProjectionRenderer().render(frame, counter: 0x12345678))
        var differs = false
        for y in 356..<388 {
            for x in 40..<760 {
                let pixel = image.pixel(x, y)
                XCTAssertEqual(pixel.last, 255)
                if !pixel.elementsEqual(marked.pixel(x, y)) { differs = true }
            }
        }
        XCTAssertTrue(differs, "Dashboard artwork must not contain the NAV-0 marker strip")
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
