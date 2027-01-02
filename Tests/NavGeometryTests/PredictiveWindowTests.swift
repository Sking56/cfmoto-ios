import Foundation
import NavGeometry
import NavPlanning
import XCTest

final class PredictiveWindowTests: XCTestCase {
    private func point(_ x: Double, _ y: Double) throws -> RouteCoordinate {
        let side = 16_384.0
        let wrapped = x - floor(x / side) * side
        return try RouteCoordinate(latitude: atan(sinh(.pi * (1 - 2 * y / side))) * 180 / .pi,
                                   longitude: wrapped / side * 360 - 180)
    }

    private func route(_ points: [RouteCoordinate]) throws -> RouteGeometry {
        let model = try RouteModel(name: "Fixture", coordinates: points, steps: [],
                                   totalDistance: 0, expectedTravelTime: 0)
        return try RouteGeometry(route: model)
    }

    func testInvalidMotionReturnsOnlyCenterAndNeighbors() throws {
        let coordinate = try point(2621.95, 6332.01)
        let center = try XCTUnwrap(VectorTile(coordinate: coordinate))
        let geometry = try route([coordinate, point(2625, 6332.01)])
        for course in [-1.0, 361, 720, .nan, .infinity] {
            XCTAssertEqual(PredictiveWindow.tiles(near: coordinate, speed: 60, course: course, route: geometry),
                           center.neighbors)
        }
        for speed in [nil, 0, -1, Double.nan, .infinity, 71] as [Double?] {
            XCTAssertEqual(PredictiveWindow.tiles(near: coordinate, speed: speed, course: 90, route: geometry),
                           center.neighbors)
        }
    }

    func testRouteTurnPrioritizesForwardTilesAndChangesWithRoute() throws {
        let start = try point(2621.95, 6332.01)
        let corner = try point(2622.15, 6332.01)
        let north = try route([start, corner, point(2622.15, 6330.5)])
        let south = try route([start, corner, point(2622.15, 6333.5)])
        let a = PredictiveWindow.tiles(near: start, speed: 60, course: 90, route: north)
        let b = PredictiveWindow.tiles(near: start, speed: 60, course: 90, route: south)
        let center = try XCTUnwrap(VectorTile(coordinate: start))
        XCTAssertEqual(a.first, center)
        XCTAssertTrue(Set(center.neighbors).isSubset(of: Set(a)))
        XCTAssertTrue(Set(center.neighbors).isSubset(of: Set(b)))
        XCTAssertLessThanOrEqual(a.count, 13)
        XCTAssertEqual(Set(a).count, a.count)
        XCTAssertTrue(a.contains(VectorTile(x: 2622, y: 6330)))
        XCTAssertFalse(b.contains(VectorTile(x: 2622, y: 6330)))
        XCTAssertNotEqual(a, b)
    }

    func testSeamAndHeadingFallbackWrapWithoutDuplicates() throws {
        let start = try point(16_383.95, 6332.5)
        let end = try point(0.9, 6332.5)
        let geometry = try route([start, end])
        let tiles = PredictiveWindow.tiles(near: start, speed: 60, course: 90, route: geometry)
        XCTAssertEqual(tiles.first, VectorTile(x: 16_383, y: 6332))
        XCTAssertTrue(tiles.contains { $0.x == 0 })
        XCTAssertEqual(Set(tiles).count, tiles.count)
        XCTAssertLessThanOrEqual(tiles.count, 13)
        let reverse = PredictiveWindow.tiles(near: start, speed: 60, course: 270, route: geometry)
        let straight = PredictiveWindow.tiles(near: start, speed: 60, course: 270, route: nil)
        XCTAssertEqual(reverse, straight)
        XCTAssertEqual(PredictiveWindow.tiles(near: start, speed: 60, course: 360, route: nil),
                       PredictiveWindow.tiles(near: start, speed: 60, course: 0, route: nil))
    }

    func testOutsideMercatorAndDistantRouteFallback() throws {
        let polar = try RouteCoordinate(latitude: 89, longitude: 0)
        XCTAssertTrue(PredictiveWindow.tiles(near: polar, speed: 20, course: 0, route: nil).isEmpty)
        let start = try point(2621.5, 6332.5)
        let distant = try route([point(2700, 6332.5), point(2705, 6332.5)])
        XCTAssertEqual(PredictiveWindow.tiles(near: start, speed: 40, course: 90, route: distant),
                       PredictiveWindow.tiles(near: start, speed: 40, course: 90, route: nil))
    }
}
