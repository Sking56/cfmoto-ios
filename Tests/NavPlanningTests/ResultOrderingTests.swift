import NavPlanning
import XCTest

final class ResultOrderingTests: XCTestCase {
    private func point(_ latitude: Double, _ longitude: Double) throws -> RouteCoordinate {
        try RouteCoordinate(latitude: latitude, longitude: longitude)
    }

    private func place(_ name: String, _ latitude: Double, _ longitude: Double,
                       subtitle: String? = nil) throws -> Destination {
        try Destination(name: name, subtitle: subtitle, coordinate: point(latitude, longitude))
    }

    func testOrdersByUnroundedDistanceAndPreservesSameNameResults() throws {
        let origin = try point(0, 0)
        let farther = try place("Cafe", 0, 0.00012, subtitle: "East")
        let nearer = try place("Cafe", 0, 0.00011, subtitle: "West")
        let same = try place("Cafe", 0, 0.00011, subtitle: "Other")
        XCTAssertEqual(ResultOrdering.nearest([farther, same, nearer], to: origin), [same, nearer, farther])
    }

    func testNilOriginAndEqualDistancesPreserveInputOrder() throws {
        let east = try place("East", 0, 1)
        let west = try place("West", 0, -1)
        let origin = try point(0, 0)
        XCTAssertEqual(ResultOrdering.nearest([west, east], to: nil), [west, east])
        XCTAssertEqual(ResultOrdering.nearest([west, east], to: origin), [west, east])
        XCTAssertEqual(ResultOrdering.nearest([], to: origin), [])
    }

    func testDateLineUsesShorterArc() throws {
        let origin = try point(0, 179.99)
        let far = try place("Far", 0, 179.8)
        let near = try place("Across", 0, -179.999)
        XCTAssertEqual(ResultOrdering.nearest([far, near], to: origin), [near, far])
        let poleA = try place("Pole A", 90, 10)
        let poleB = try place("Pole B", 90, -120)
        XCTAssertEqual(ResultOrdering.nearest([poleB, poleA], to: try point(90, 0)), [poleB, poleA])
    }
}
