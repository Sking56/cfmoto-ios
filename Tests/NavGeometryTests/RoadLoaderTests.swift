import Foundation
import NavPlanning
import NavGeometry
import XCTest

private actor FixtureRoads: RoadProviding {
    var seen: [RoadCell] = []
    func fetch(_ cell: RoadCell) async throws -> Data {
        seen.append(cell)
        let y = cell.south + 0.01
        return Data("""
        {"type":"FeatureCollection","features":[{"type":"Feature","properties":{"name":"Example"},"geometry":{"type":"LineString","coordinates":[[\(cell.west),\(y)],[\(cell.east),\(y)]]}}]}
        """.utf8)
    }
}

final class RoadLoaderTests: XCTestCase {
    private func route(end: Double) throws -> RouteModel {
        let coordinates = try [-122.41, end].map { try RouteCoordinate(latitude: 37.79, longitude: $0) }
        return try RouteModel(name: "Test", coordinates: coordinates, steps: [],
                              totalDistance: 2000, expectedTravelTime: 120)
    }

    func testCacheAcrossLaunchAndExtensionOnlyFetchesNewAreas() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = FixtureRoads()
        let first = RoadLoader(provider: provider, cache: RoadCache(directory: directory))
        let initial = try route(end: -122.405)
        let downloaded = try await first.prepare(initial, online: true)
        XCTAssertEqual(downloaded.cached, 1)
        let next = RoadLoader(provider: provider, cache: RoadCache(directory: directory))
        let reroute = try route(end: -122.39)
        let offline = try await next.prepare(reroute, online: false)
        XCTAssertEqual(offline.ready, 1)
        XCTAssertEqual(offline.total, 2)
        let before = await provider.seen
        XCTAssertEqual(before.count, 1)
        let extended = try await next.prepare(reroute, online: true)
        let after = await provider.seen
        XCTAssertEqual(after.count, 2)
        XCTAssertEqual(Set(after).count, 2)
        XCTAssertEqual(extended.ready, 2)
        for point in reroute.coordinates {
            let view = RouteViewport(center: point, heading: 0, metersPerPixel: 1)
            XCTAssertFalse(try XCTUnwrap(extended.map).visible(in: view).isEmpty)
        }
        try await next.clear()
        let cleared = try await next.prepare(initial, online: false)
        XCTAssertNil(cleared.map)
    }

    func testLongRouteReportsPartialCoverage() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = FixtureRoads()
        let loader = RoadLoader(provider: provider, cache: RoadCache(directory: directory))
        let limited = try await loader.prepare(route(end: -121.0), online: true)
        XCTAssertEqual(limited.ready, 8)
        XCTAssertTrue(limited.limited)
    }
}
