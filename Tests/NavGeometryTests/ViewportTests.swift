import Foundation
import NavGeometry
import NavPlanning
import XCTest

final class ViewportTests: XCTestCase {
    private func coordinate(_ latitude: Double, _ longitude: Double) throws -> RouteCoordinate {
        try RouteCoordinate(latitude: latitude, longitude: longitude)
    }

    func testHeadingUpAndFixedVehicle() throws {
        let center = try coordinate(0, 0)
        let north = try coordinate(0.001, 0)
        let east = try coordinate(0, 0.001)
        let northUp = RouteViewport(center: center, heading: 0, metersPerPixel: 1)
        XCTAssertEqual(northUp.project(center).x, 400, accuracy: 0.001)
        XCTAssertEqual(northUp.project(center).y, 259, accuracy: 0.001)
        XCTAssertEqual(northUp.project(north).x, 400, accuracy: 0.001)
        XCTAssertLessThan(northUp.project(north).y, 150)
        XCTAssertGreaterThan(northUp.project(east).x, 510)

        let eastUp = RouteViewport(center: center, heading: 90, metersPerPixel: 2)
        XCTAssertEqual(eastUp.project(east).x, 400, accuracy: 0.001)
        XCTAssertEqual(eastUp.project(east).y, 259 - 55.5975, accuracy: 0.1)
        XCTAssertEqual(eastUp.project(north).x, 400 - 55.5975, accuracy: 0.1)
    }

    func testDateLineAndHighLatitude() throws {
        let viewport = RouteViewport(center: try coordinate(80, 179.999), heading: 0, metersPerPixel: 1)
        let across = viewport.project(try coordinate(80, -179.999))
        XCTAssertGreaterThan(across.x, 430)
        XCTAssertLessThan(across.x, 440)
        XCTAssertEqual(across.y, 259, accuracy: 0.01)
        let reverse = RouteViewport(center: try coordinate(80, -179.999), heading: 360, metersPerPixel: 1)
            .project(try coordinate(80, 179.999))
        XCTAssertLessThan(reverse.x, 370)
        XCTAssertGreaterThan(reverse.x, 360)
    }

    func testInvalidProjectionInputsUseSafeDefaults() throws {
        let viewport = RouteViewport(center: try coordinate(90, 0), heading: .nan, metersPerPixel: 0)
        let point = viewport.project(try coordinate(89.999, 90))
        XCTAssertTrue(point.x.isFinite)
        XCTAssertTrue(point.y.isFinite)
        XCTAssertEqual(viewport.metersPerPixel, 1)
    }

    func testZoomRespondsSmoothlyToSpeedAndTurns() {
        var filter = ViewportFilter()
        let start = Date(timeIntervalSince1970: 100)
        let slow = filter.update(speed: 0, distanceToTurn: 1000, time: start)
        let moving = filter.update(speed: 36, distanceToTurn: 1000, time: start.addingTimeInterval(1))
        XCTAssertEqual(slow, 0.4, accuracy: 0.001)
        XCTAssertGreaterThan(moving, slow)
        XCTAssertLessThan(moving, 3.5)
        let cruise = filter.update(speed: 36, distanceToTurn: 1000, time: start.addingTimeInterval(30))
        let approach = filter.update(speed: 36, distanceToTurn: 10, time: start.addingTimeInterval(31))
        XCTAssertLessThan(approach, cruise)
        XCTAssertGreaterThan(approach, 0.55)
        let close = filter.update(speed: 36, distanceToTurn: 10, time: start.addingTimeInterval(50))
        XCTAssertEqual(close, 0.55, accuracy: 0.01)
    }

    func testNoiseAndNonIncreasingTimeDoNotJitter() {
        var filter = ViewportFilter()
        let start = Date(timeIntervalSince1970: 100)
        let initial = filter.update(speed: 18, distanceToTurn: 500, time: start)
        let noisy = filter.update(speed: 18.2, distanceToTurn: 500, time: start.addingTimeInterval(1))
        XCTAssertEqual(noisy, initial, accuracy: 0.001)
        XCTAssertEqual(filter.update(speed: 36, distanceToTurn: 0, time: start), noisy)
        let missing = filter.update(speed: nil, distanceToTurn: 500, time: start.addingTimeInterval(2))
        XCTAssertEqual(missing, initial, accuracy: 0.08)
    }
}
