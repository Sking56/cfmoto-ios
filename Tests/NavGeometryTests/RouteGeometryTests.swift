import Foundation
import XCTest
import NavPlanning
import NavGeometry

final class RouteGeometryTests: XCTestCase {
    private func coordinate(_ latitude: Double, _ longitude: Double) throws -> RouteCoordinate {
        try RouteCoordinate(latitude: latitude, longitude: longitude)
    }

    private func route(_ points: [RouteCoordinate]) throws -> RouteModel {
        try RouteModel(name: "Geometry fixture", coordinates: points, steps: [],
                       totalDistance: 0, expectedTravelTime: 0)
    }

    func testDistanceIndexAndLocalBearings() throws {
        let a = try coordinate(0, 0)
        let b = try coordinate(0, 0.01)
        let c = try coordinate(0.01, 0.01)
        let geometry = try RouteGeometry(route: route([a, a, b, b, c]))
        let leg = 6_371_000 * Double.pi / 180 * 0.01
        XCTAssertEqual(geometry.length, leg * 2, accuracy: 0.01)
        let halfway = geometry.coordinate(at: leg / 2)
        XCTAssertEqual(halfway.latitude, 0, accuracy: 1e-8)
        XCTAssertEqual(halfway.longitude, 0.005, accuracy: 1e-8)
        XCTAssertEqual(geometry.bearing(at: leg / 2), 90, accuracy: 1e-6)
        XCTAssertEqual(geometry.bearing(at: leg + 1), 0, accuracy: 1e-6)
        XCTAssertEqual(geometry.bearing(at: geometry.length), 0, accuracy: 1e-6)
        XCTAssertEqual(geometry.coordinate(at: -.infinity), a)
        XCTAssertEqual(geometry.coordinate(at: .infinity), c)
        XCTAssertEqual(geometry.coordinate(at: .nan), a)
    }

    func testSectionsIncludeCornersAndReverse() throws {
        let a = try coordinate(0, 0)
        let b = try coordinate(0, 0.01)
        let c = try coordinate(0.01, 0.01)
        let geometry = try RouteGeometry(route: route([a, b, c]))
        let section = geometry.section(from: geometry.length * 0.25, to: geometry.length * 0.75)
        XCTAssertEqual(section.count, 3)
        XCTAssertEqual(section[1], b)
        XCTAssertEqual(geometry.section(from: geometry.length * 0.75, to: geometry.length * 0.25),
                       Array(section.reversed()))
        XCTAssertEqual(geometry.section(from: -100, to: 0), [a])
        XCTAssertEqual(geometry.section(from: -100, to: geometry.length + 100), [a, b, c])
    }

    func testAntimeridianUsesShortArc() throws {
        let a = try coordinate(0, 179.99)
        let b = try coordinate(0, -179.99)
        let geometry = try RouteGeometry(route: route([a, b]))
        XCTAssertEqual(geometry.length, 6_371_000 * Double.pi / 180 * 0.02, accuracy: 0.01)
        let middle = geometry.coordinate(at: geometry.length / 2)
        XCTAssertEqual(abs(middle.longitude), 180, accuracy: 1e-8)
        XCTAssertEqual(geometry.bearing(at: geometry.length / 2), 90, accuracy: 1e-6)
        let west = try RouteGeometry(route: route([b, a]))
        XCTAssertEqual(west.bearing(at: west.length / 2), 270, accuracy: 1e-6)
    }

    func testDegenerateAndAntipodalRoutesRejected() throws {
        let a = try coordinate(0, 0)
        let opposite = try coordinate(0, 180)
        XCTAssertThrowsError(try RouteGeometry(route: route([a, a])))
        XCTAssertThrowsError(try RouteGeometry(route: route([a, opposite])))
    }
}
