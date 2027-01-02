import NavGeometry
import NavPlanning
import XCTest

final class RoadCoveragePlanTests: XCTestCase {
    private func route(_ points: [(Double, Double)]) throws -> RouteModel {
        let coordinates = try points.map { try RouteCoordinate(latitude: $0.0, longitude: $0.1) }
        return try RouteModel(name: "Coverage", coordinates: coordinates, steps: [],
                              totalDistance: 0, expectedTravelTime: 0)
    }

    func testFollowsRouteInBothDirections() throws {
        let east = try route([(37.01, -122.01), (37.01, -121.93)])
        let west = try route([(37.01, -121.93), (37.01, -122.01)])
        let forward = RoadCoveragePlan.cells(for: east)
        let reverse = RoadCoveragePlan.cells(for: west)
        XCTAssertEqual(forward.first, RoadCell(x: -6101, y: 1850))
        XCTAssertEqual(reverse.first, RoadCell(x: -6097, y: 1850))
        XCTAssertEqual(forward.map(\.x), [-6101, -6100, -6099, -6098, -6097])
        XCTAssertEqual(reverse.map(\.x), [-6097, -6098, -6099, -6100, -6101])
        XCTAssertEqual(Set(forward), Set(reverse))
    }

    func testPaddingIncludesAdjacentCellsAtGridCorner() throws {
        let corner = try route([(37.0005, -122.0005), (37.0006, -122.0004)])
        let cells = RoadCoveragePlan.cells(for: corner)
        XCTAssertEqual(cells.first, RoadCell(x: -6101, y: 1850))
        XCTAssertEqual(Set(cells), Set([
            RoadCell(x: -6101, y: 1850), RoadCell(x: -6100, y: 1850),
            RoadCell(x: -6101, y: 1849), RoadCell(x: -6100, y: 1849)
        ]))
        XCTAssertEqual(cells.count, Set(cells).count)
        XCTAssertEqual(cells, RoadCoveragePlan.cells(for: corner))
    }

    func testRepeatedPointsAndRerouteUseSamePlanner() throws {
        let simple = try route([(37.01, -122.01), (37.01, -121.97)])
        let repeated = try route([(37.01, -122.01), (37.01, -122.01),
                                  (37.01, -121.97), (37.01, -121.97)])
        XCTAssertEqual(RoadCoveragePlan.cells(for: simple), RoadCoveragePlan.cells(for: repeated))
        let reroute = try route([(38.01, -121.99), (38.01, -121.95)])
        XCTAssertEqual(RoadCoveragePlan.cells(for: reroute).first, RoadCell(x: -6100, y: 1900))
        let stationary = try route([(37.01, -122.01), (37.01, -122.01)])
        XCTAssertEqual(RoadCoveragePlan.cells(for: stationary), [RoadCell(x: -6101, y: 1850)])
    }

    func testLimitsAndLongRoutes() throws {
        let long = try route([(37.01, -124.7), (37.01, -67)])
        XCTAssertTrue(RoadCoveragePlan.cells(for: long, limit: 0).isEmpty)
        XCTAssertTrue(RoadCoveragePlan.cells(for: long, limit: -1).isEmpty)
        XCTAssertEqual(RoadCoveragePlan.cells(for: long, limit: 1).count, 1)
        XCTAssertEqual(RoadCoveragePlan.cells(for: long).count, 8)
        let capped = RoadCoveragePlan.cells(for: long, limit: Int.max)
        XCTAssertEqual(capped.count, 64)
        XCTAssertEqual(Set(capped).count, capped.count)
    }

    func testBoundingBoxAndSegmentEntry() throws {
        let outside = try route([(10, -130), (15, -126)])
        XCTAssertTrue(RoadCoveragePlan.cells(for: outside).isEmpty)
        let entering = try route([(35.01, -130), (35.01, -120)])
        let cells = RoadCoveragePlan.cells(for: entering)
        XCTAssertEqual(cells.first, RoadCell(x: -6250, y: 1750))
        XCTAssertTrue(cells.allSatisfy { $0.west >= -125 && $0.east <= -66.9 + 1e-9 &&
            $0.south >= 24.4 - 1e-9 && $0.north <= 49.4 + 1e-9 })
    }
}
