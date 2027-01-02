import Foundation
import NavGeometry
import NavPlanning
import XCTest

final class VectorTileWindowTests: XCTestCase {
    func testPublicSampleAndWrapping() throws {
        let sample = try RouteCoordinate(latitude: 37.779398571318765, longitude: -122.398681640625)
        let tile = try XCTUnwrap(VectorTile(coordinate: sample))
        XCTAssertEqual(tile, VectorTile(x: 2621, y: 6332))
        XCTAssertEqual(tile.neighbors.first, tile)
        XCTAssertEqual(Set(tile.neighbors).count, 9)
        let edge = try RouteCoordinate(latitude: 0, longitude: 180)
        let east = try XCTUnwrap(VectorTile(coordinate: edge))
        XCTAssertEqual(east.x, 0)
        XCTAssertTrue(east.neighbors.contains(VectorTile(x: 16383, y: 8192)))
        XCTAssertEqual(VectorTile(x: 0, y: 0).neighbors.count, 6)
        XCTAssertNil(VectorTile(coordinate: try RouteCoordinate(latitude: 90, longitude: 0)))
        XCTAssertTrue(VectorTile(x: -1, y: 0).neighbors.isEmpty)
    }

    func testStorageExcludesExpiredAndUnrelatedFiles() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = VectorCache(directory: directory)
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let first = VectorTile(x: 100, y: 200)
        try await cache.store(Data([3, 4]), for: first, now: start)
        try await cache.store(Data([1]), for: VectorTile(x: 100, y: 201), now: start.addingTimeInterval(10))
        let other = directory.appendingPathComponent("sample.pbf")
        try Data([1]).write(to: other)
        let all = try await cache.storage(now: start.addingTimeInterval(10))
        XCTAssertEqual(all.count, 2)
        XCTAssertEqual(all.bytes, 99)
        let later = try await cache.storage(now: start.addingTimeInterval(7 * 86400))
        XCTAssertEqual(later.count, 1)
        XCTAssertEqual(later.bytes, 49)
        try await cache.clear()
        let empty = try await cache.storage()
        XCTAssertEqual(empty.bytes, 0)
        XCTAssertEqual(try Data(contentsOf: other), Data([1]))
    }
}
