import Foundation
import NavGeometry
import NavPlanning
import XCTest

private func simulationVector() -> Data {
    func varint(_ value: Int) -> [UInt8] {
        var n = value
        var result: [UInt8] = []
        while n >= 128 {
            result.append(UInt8(n & 127) | 128)
            n >>= 7
        }
        result.append(UInt8(n))
        return result
    }
    func integer(_ field: Int, _ value: Int) -> [UInt8] {
        varint(field << 3) + varint(value)
    }
    func bytes(_ field: Int, _ value: [UInt8]) -> [UInt8] {
        varint(field << 3 | 2) + varint(value.count) + value
    }
    let commands = [9, 400, 400, 10, 600, 0].flatMap { varint($0) }
    let feature = integer(3, 2) + bytes(4, commands)
    let layer = bytes(1, Array("transportation".utf8)) + bytes(2, feature)
        + integer(5, 4096) + integer(15, 2)
    return Data(bytes(3, layer))
}

private actor SimulationProvider: VectorProviding {
    private(set) var requests: [VectorTile] = []
    private var offline = false

    func setOffline(_ value: Bool) { offline = value }

    func fetch(_ tile: VectorTile) async throws -> Data {
        requests.append(tile)
        if offline { throw URLError(.notConnectedToInternet) }
        return simulationVector()
    }
}

private final class SimulationClock: @unchecked Sendable {
    private let lock = NSLock()
    private var time: TimeInterval = 10_000

    func now() -> TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return time
    }

    func advance(_ interval: TimeInterval) {
        lock.lock()
        time += interval
        lock.unlock()
    }
}

final class SimulatedRideTests: XCTestCase {
    private func coordinate(_ longitude: Double, latitude: Double = 0) throws -> RouteCoordinate {
        try RouteCoordinate(latitude: latitude, longitude: longitude)
    }

    private func geometry(_ coordinates: [RouteCoordinate]) throws -> RouteGeometry {
        try RouteGeometry(route: RouteModel(name: "Simulated highway", coordinates: coordinates,
                                           steps: [], totalDistance: 100_000, expectedTravelTime: 3600))
    }

    func testPredictiveRideRerouteOutageAndRecovery() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = SimulationClock()
        let provider = SimulationProvider()
        let cache = VectorCache(directory: directory)
        let loader = LiveMapLoader(provider: provider, cache: cache,
                                   budget: RollingMapBudget(mebibytes: 36, interval: 3600),
                                   uptime: { clock.now() })
        let route = try geometry([coordinate(0), coordinate(0.5)])
        var recovery = MapRecovery()
        var downloaded = 0

        // Each step crosses several z14 tiles, as on a long highway ride.
        for step in 0..<6 {
            let point = try coordinate(Double(step) * 0.04)
            let tiles = PredictiveWindow.tiles(near: point, speed: 30, course: 90, route: route)
            XCTAssertEqual(tiles.first, VectorTile(coordinate: point))
            XCTAssertLessThanOrEqual(tiles.count, 13)
            XCTAssertEqual(Set(tiles).count, tiles.count)
            let result = try await loader.fill(near: point, tiles: tiles)
            XCTAssertFalse(result.unavailable)
            downloaded += result.downloaded
            recovery.succeeded()
            clock.advance(120)
        }
        XCTAssertGreaterThan(downloaded, 32)
        let requests = await provider.requests
        XCTAssertGreaterThan(requests.count, 32)

        let turn = try coordinate(0.24)
        let branch = try geometry([turn, coordinate(0.24, latitude: 0.1)])
        let north = try coordinate(0.24, latitude: 0.04)
        let branchTiles = PredictiveWindow.tiles(near: north, speed: 25, course: 0, route: branch)
        XCTAssertEqual(branchTiles.first, VectorTile(coordinate: north))
        XCTAssertLessThanOrEqual(branchTiles.count, 13)

        await provider.setOffline(true)
        let failed = try await loader.fill(near: north, tiles: branchTiles)
        XCTAssertTrue(failed.unavailable)
        XCTAssertEqual(failed.downloaded, 0)
        XCTAssertGreaterThan(recovery.failed(), 0)
        _ = recovery.connectivityChanged(available: false)
        await provider.setOffline(false)
        XCTAssertTrue(recovery.connectivityChanged(available: true))
        let restored = try await loader.fill(near: north, tiles: branchTiles)
        XCTAssertFalse(restored.unavailable)
        XCTAssertGreaterThan(restored.downloaded, 0)
        recovery.succeeded()
        _ = recovery.connectivityChanged(available: false)
        XCTAssertFalse(recovery.connectivityChanged(available: true))

        let before = await provider.requests
        let cached = try await loader.fill(near: north, tiles: branchTiles)
        XCTAssertEqual(cached.downloaded, 0)
        let after = await provider.requests
        XCTAssertEqual(before, after)
    }

    func testLoaderBudgetExhaustionAndReplenishment() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = SimulationClock()
        let provider = SimulationProvider()
        let loader = LiveMapLoader(provider: provider, cache: VectorCache(directory: directory),
                                   budget: RollingMapBudget(mebibytes: 12, interval: 60),
                                   uptime: { clock.now() })
        let point = try coordinate(1)
        let center = try XCTUnwrap(VectorTile(coordinate: point))

        // Failed transfers retain the full 5 MiB reservation.
        await provider.setOffline(true)
        for _ in 0..<2 {
            let failed = try await loader.fill(near: point, tiles: [center])
            XCTAssertTrue(failed.unavailable)
            XCTAssertFalse(failed.limited)
        }
        await provider.setOffline(false)
        let exhausted = try await loader.fill(near: point, tiles: [center])
        XCTAssertTrue(exhausted.limited)
        let delay = try XCTUnwrap(exhausted.retryAfter)
        XCTAssertGreaterThan(delay, 0)
        let before = await provider.requests
        XCTAssertEqual(before, [center, center])

        clock.advance(delay)
        let restored = try await loader.fill(near: point, tiles: [center])
        XCTAssertFalse(restored.limited)
        XCTAssertFalse(restored.unavailable)
        XCTAssertEqual(restored.downloaded, 1)
        let after = await provider.requests
        XCTAssertEqual(after, [center, center, center])
    }

    func testForwardRouteTilesPrecedeOppositeNeighbors() throws {
        // Start near the eastern edge of a z14 tile on the equator.
        let point = try coordinate(0.019775390625)
        let center = try XCTUnwrap(VectorTile(coordinate: point))
        let east = VectorTile(x: center.x + 1, y: center.y)
        let west = VectorTile(x: center.x - 1, y: center.y)
        let route = try geometry([point, coordinate(0.2)])
        let tiles = PredictiveWindow.tiles(near: point, speed: 30, course: 90, route: route)
        XCTAssertEqual(tiles.first, center)
        XCTAssertLessThan(try XCTUnwrap(tiles.firstIndex(of: east)),
                          try XCTUnwrap(tiles.firstIndex(of: west)))
        XCTAssertTrue(Set(center.neighbors).isSubset(of: Set(tiles)))

        // A stale or reverse route must not pull the prediction behind the rider.
        let reverse = try geometry([coordinate(0.2), point])
        let reversed = PredictiveWindow.tiles(near: point, speed: 30, course: 90, route: reverse)
        let noRoute = PredictiveWindow.tiles(near: point, speed: 30, course: 90, route: nil)
        XCTAssertEqual(reversed, noRoute)
    }

    func testRecoveryBackoffAndConnectivity() {
        var recovery = MapRecovery()
        XCTAssertFalse(recovery.connectivityChanged(available: true))
        XCTAssertEqual((0..<7).map { _ in recovery.failed() }, [2, 4, 8, 16, 32, 60, 60])
        XCTAssertFalse(recovery.connectivityChanged(available: false))
        XCTAssertTrue(recovery.connectivityChanged(available: true))
        XCTAssertFalse(recovery.connectivityChanged(available: true))
        recovery.succeeded()
        XCTAssertEqual(recovery.failed(), 2)
    }

    func testRollingReservationExpiresAndRefunds() {
        let clock = SimulationClock()
        var budget = RollingMapBudget(mebibytes: 1, interval: 60)
        let half = 512 * 1024
        XCTAssertTrue(budget.reserve(bytes: half, at: clock.now()))
        clock.advance(10)
        XCTAssertTrue(budget.reserve(bytes: half, at: clock.now()))
        budget.refund(bytes: half / 2)
        XCTAssertTrue(budget.reserve(bytes: half / 2, at: clock.now()))
        XCTAssertFalse(budget.reserve(bytes: 1, at: clock.now()))
        XCTAssertGreaterThan(budget.delay(for: half, at: clock.now()), 0)
        clock.advance(51)
        XCTAssertTrue(budget.reserve(bytes: half, at: clock.now()))
        clock.advance(61)
        XCTAssertEqual(budget.delay(for: 1024 * 1024, at: clock.now()), 0)
        XCTAssertTrue(budget.reserve(bytes: 1024 * 1024, at: clock.now()))
    }
}
