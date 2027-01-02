import NavPlanning
import XCTest

final class SearchDistanceTests: XCTestCase {
    private func point(_ latitude: Double = 0, _ longitude: Double = 0) throws -> RouteCoordinate {
        try RouteCoordinate(latitude: latitude, longitude: longitude)
    }

    func testMissingAndNearbyLocations() throws {
        let origin = try point()
        XCTAssertNil(SearchDistance.label(from: nil, to: origin, metric: true))
        XCTAssertEqual(SearchDistance.label(from: origin, to: origin, metric: false), "Nearby")
        XCTAssertEqual(SearchDistance.label(from: origin, to: try point(0, 0.0001), metric: true), "Nearby")
    }

    func testCompactMetricAndImperialLabels() throws {
        let origin = try point()
        let destination = try point(0, 0.01)
        XCTAssertEqual(SearchDistance.label(from: origin, to: destination, metric: true), "1.1 km")
        XCTAssertEqual(SearchDistance.label(from: origin, to: destination, metric: false), "0.7 mi")
        XCTAssertEqual(SearchDistance.label(from: origin, to: try point(0, 0.1), metric: true), "11 km")
        XCTAssertEqual(SearchDistance.label(from: origin, to: try point(0, 0.1), metric: false), "6.9 mi")
    }

    func testCrossesAntimeridianByShortArc() throws {
        let west = try point(0, 179.99)
        let east = try point(0, -179.99)
        XCTAssertEqual(SearchDistance.label(from: west, to: east, metric: true), "2.2 km")
        XCTAssertEqual(SearchDistance.label(from: east, to: west, metric: true), "2.2 km")
        XCTAssertEqual(SearchDistance.label(from: try point(0, 180), to: try point(0, -180), metric: true), "Nearby")
    }
}
