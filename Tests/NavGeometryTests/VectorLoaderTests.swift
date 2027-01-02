import Foundation
@testable import NavGeometry
import NavPlanning
import XCTest

// Minimal uncompressed MVT with one transportation LineString.
private func roadTile() -> Data {
    func varint(_ value: Int) -> [UInt8] {
        var n = value
        var bytes: [UInt8] = []
        while n >= 128 {
            bytes.append(UInt8(n & 127) | 128)
            n >>= 7
        }
        bytes.append(UInt8(n))
        return bytes
    }
    func integer(_ field: Int, _ value: Int) -> [UInt8] {
        varint(field << 3) + varint(value)
    }
    func bytes(_ field: Int, _ value: [UInt8]) -> [UInt8] {
        varint((field << 3) | 2) + varint(value.count) + value
    }
    let commands = [9, 400, 400, 10, 600, 0].flatMap { varint($0) }
    let feature = integer(3, 2) + bytes(4, commands)
    let layer = bytes(1, Array("transportation".utf8)) + bytes(2, feature) +
        integer(5, 4096) + integer(15, 2)
    return Data(bytes(3, layer))
}

private actor FixtureVectors: VectorProviding {
    private(set) var seen: [VectorTile] = []
    func fetch(_ tile: VectorTile) async throws -> Data {
        seen.append(tile)
        return roadTile()
    }
}

private actor BlockingVectors: VectorProviding {
    let starts: AsyncStream<Void>
    private let signal: AsyncStream<Void>.Continuation

    init() {
        (starts, signal) = AsyncStream<Void>.makeStream()
    }

    func fetch(_ tile: VectorTile) async throws -> Data {
        signal.yield(())
        try await Task.sleep(for: .seconds(60))
        return roadTile()
    }
}

final class VectorLoaderTests: XCTestCase {
    private func route(delta: Double) throws -> RouteModel {
        // Start at a tile center to avoid the corridor touching a neighboring tile.
        let x = 2619.5, y = 6330.5, side = 16384.0
        let lon = x / side * 360 - 180
        let lat = atan(sinh(.pi * (1 - 2 * y / side))) * 180 / .pi
        let points = try [lon, lon + delta].map { try RouteCoordinate(latitude: lat, longitude: $0) }
        return try RouteModel(name: "Fixture", coordinates: points, steps: [],
                              totalDistance: 1000, expectedTravelTime: 100)
    }

    func testOfflinePersistenceAndReplacementReuse() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let provider = FixtureVectors()
        let loader = VectorLoader(provider: provider, cache: VectorCache(directory: dir))
        let initial = try route(delta: 0.0001)
        let empty = try await loader.prepare(initial, online: false)
        XCTAssertNil(empty.map)
        let before = await provider.seen
        XCTAssertTrue(before.isEmpty)
        let first = try await loader.prepare(initial, online: true)
        XCTAssertEqual(first.ready, 1)
        XCTAssertEqual(first.cached, 1)

        let reopened = VectorLoader(provider: provider, cache: VectorCache(directory: dir))
        let replacement = try route(delta: 0.05)
        let offline = try await reopened.prepare(replacement, online: false)
        XCTAssertEqual(offline.ready, 1)
        XCTAssertGreaterThan(offline.total, offline.ready)
        let afterOffline = await provider.seen
        XCTAssertEqual(afterOffline.count, 1)

        let extended = try await reopened.prepare(replacement, online: true)
        let fetched = await provider.seen
        XCTAssertEqual(extended.ready, extended.total)
        XCTAssertEqual(Set(fetched).count, fetched.count)
        XCTAssertEqual(fetched.count, extended.total)
        try await reopened.clear()
        let cleared = try await reopened.prepare(initial, online: false)
        XCTAssertNil(cleared.map)
    }

    func testLimitAndDateline() throws {
        let plan = VectorPlan.tiles(for: try route(delta: 1))
        XCTAssertEqual(plan.tiles.count, 8)
        XCTAssertTrue(plan.limited)
        let points = try [179.999, -179.999].map { try RouteCoordinate(latitude: 0.01, longitude: $0) }
        let crossing = try RouteModel(name: "Dateline", coordinates: points, steps: [],
                                      totalDistance: 200, expectedTravelTime: 20)
        let tiles = VectorPlan.tiles(for: crossing).tiles
        XCTAssertTrue(tiles.contains { $0.x == 0 })
        XCTAssertTrue(tiles.contains { $0.x == 16383 })
    }

    func testCacheNamespacesAreIndependent() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let roads = RoadCache(directory: dir)
        let vectors = VectorCache(directory: dir)
        let cell = RoadCell(x: 12, y: 34)
        let tile = VectorTile(x: 12, y: 34)
        try await roads.store(Data([1]), for: cell)
        try await vectors.store(roadTile(), for: tile)
        try await vectors.clear()
        let road = await roads.load(cell)
        let vector = await vectors.load(tile)
        XCTAssertEqual(road, Data([1]))
        XCTAssertNil(vector)
    }

    func testCancellationAndClearInvalidatePendingFetch() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let provider = BlockingVectors()
        let loader = VectorLoader(provider: provider, cache: VectorCache(directory: dir))
        let initial = try route(delta: 0.0001)
        let task = Task { try await loader.prepare(initial, online: true) }
        var starts = provider.starts.makeAsyncIterator()
        _ = await starts.next()
        try await loader.clear()
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        let offline = try await loader.prepare(initial, online: false)
        XCTAssertNil(offline.map)
    }
}
