import Foundation
import NavGeometry
import NavPlanning
import XCTest

// One valid transportation line in an uncompressed MVT.
private func liveRoadTile() -> Data {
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

private enum LiveTestError: Error { case offline }

private actor LiveVectors: VectorProviding {
    enum Mode: Sendable {
        case valid, invalid, failure, blocking, large
    }

    private let mode: Mode
    private(set) var seen: [VectorTile] = []
    let starts: AsyncStream<Void>
    private let started: AsyncStream<Void>.Continuation

    init(_ mode: Mode = .valid) {
        self.mode = mode
        (starts, started) = AsyncStream<Void>.makeStream()
    }

    func fetch(_ tile: VectorTile) async throws -> Data {
        seen.append(tile)
        started.yield(())
        switch mode {
        case .valid:
            return liveRoadTile()
        case .invalid:
            return Data([0xff, 0xff])
        case .failure:
            throw LiveTestError.offline
        case .blocking:
            try await Task.sleep(for: .seconds(30))
            return liveRoadTile()
        case .large:
            // Unknown length-delimited protobuf field after the valid layer.
            // Keep each response just below the 4 MiB per-tile limit.
            let size = 4 * 1024 * 1024 - 128
            var n = size
            var length: [UInt8] = []
            while n >= 128 {
                length.append(UInt8(n & 127) | 128)
                n >>= 7
            }
            length.append(UInt8(n))
            var data = liveRoadTile()
            data.append(contentsOf: [0x7a] + length)
            data.append(Data(repeating: 0, count: size))
            return data
        }
    }
}

final class LiveMapLoaderTests: XCTestCase {
    private func coordinate(x: Double, y: Double) throws -> RouteCoordinate {
        let lon = x / 16384 * 360 - 180
        let lat = atan(sinh(.pi * (1 - 2 * y / 16384))) * 180 / .pi
        return try RouteCoordinate(latitude: lat, longitude: lon)
    }

    private func directory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    func testCenterFirstAndSharedDiskReuse() async throws {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = VectorCache(directory: dir)
        let provider = LiveVectors()
        let live = LiveMapLoader(provider: provider, cache: cache)
        let point = try coordinate(x: 2620.5, y: 6331.5)
        let center = try XCTUnwrap(VectorTile(coordinate: point))
        let first = try await live.fill(near: point) { first in
            let requested = await provider.seen
            XCTAssertEqual(first, requested.count == 1)
            if first {
                let saved = await cache.load(center)
                XCTAssertNotNil(saved)
            }
        }
        let seen = await provider.seen
        XCTAssertEqual(seen, center.neighbors)
        XCTAssertEqual(first.downloaded, 9)
        XCTAssertEqual(first.cached, 0)
        XCTAssertFalse(first.unavailable)
        XCTAssertFalse(first.limited)

        let again = try await live.fill(near: point) { _ in
            XCTFail("Cache hits must not report a new download")
        }
        let after = await provider.seen
        XCTAssertEqual(after, seen)
        XCTAssertEqual(again.downloaded, 0)
        XCTAssertEqual(again.cached, 9)

        // The route loader shares the same disk namespace and can read this window.
        let routes = VectorLoader(provider: provider, cache: cache)
        let map = try await routes.window(near: point)
        XCTAssertNotNil(map)
        let reopened = LiveMapLoader(provider: provider, cache: VectorCache(directory: dir))
        let persisted = try await reopened.fill(near: point)
        XCTAssertEqual(persisted.cached, 9)
        XCTAssertEqual(persisted.downloaded, 0)
        let finalSeen = await provider.seen
        XCTAssertEqual(finalSeen, seen)
    }

    func testOverlappingWindowsReuseTiles() async throws {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let provider = LiveVectors()
        let loader = LiveMapLoader(provider: provider, cache: VectorCache(directory: dir))
        _ = try await loader.fill(near: coordinate(x: 2620.5, y: 6331.5))
        let moved = try await loader.fill(near: coordinate(x: 2621.5, y: 6331.5))
        XCTAssertEqual(moved.cached, 6)
        XCTAssertEqual(moved.downloaded, 3)
        let seen = await provider.seen
        XCTAssertEqual(seen.count, 12)
        XCTAssertEqual(Set(seen).count, seen.count)
    }

    func testStopsOnInvalidDataOrProviderFailure() async throws {
        for mode in [LiveVectors.Mode.invalid, .failure] {
            let dir = directory()
            defer { try? FileManager.default.removeItem(at: dir) }
            let cache = VectorCache(directory: dir)
            let provider = LiveVectors(mode)
            let loader = LiveMapLoader(provider: provider, cache: cache)
            let point = try coordinate(x: 2620.5, y: 6331.5)
            let result = try await loader.fill(near: point)
            XCTAssertTrue(result.unavailable)
            XCTAssertEqual(result.downloaded, 0)
            let seen = await provider.seen
            XCTAssertEqual(seen.count, 1)
            let stored = try await cache.storage()
            XCTAssertEqual(stored.count, 0)
        }
    }

    func testCancellationStopsFetchAndDoesNotStore() async throws {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = VectorCache(directory: dir)
        let provider = LiveVectors(.blocking)
        let loader = LiveMapLoader(provider: provider, cache: cache)
        let point = try coordinate(x: 2620.5, y: 6331.5)
        let task = Task { try await loader.fill(near: point) }
        var starts = provider.starts.makeAsyncIterator()
        _ = await starts.next()
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        let seen = await provider.seen
        XCTAssertEqual(seen.count, 1)
        let stored = try await cache.storage()
        XCTAssertEqual(stored.count, 0)
    }

    func testRequestLimitIsPerRide() async throws {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let provider = LiveVectors()
        let loader = LiveMapLoader(provider: provider, cache: VectorCache(directory: dir))
        var last: LiveMapResult?
        for x in [2620.5, 2630.5, 2640.5, 2650.5, 2660.5] {
            last = try await loader.fill(near: coordinate(x: x, y: 6331.5))
        }
        XCTAssertTrue(try XCTUnwrap(last).limited)
        let seen = await provider.seen
        XCTAssertEqual(seen.count, 32)
        XCTAssertEqual(Set(seen).count, 32)
    }

    func testLargeResponsesRespectTransferBudget() async throws {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let provider = LiveVectors(.large)
        let loader = LiveMapLoader(provider: provider, cache: VectorCache(directory: dir))
        let result = try await loader.fill(near: coordinate(x: 2620.5, y: 6331.5))
        let seen = await provider.seen
        XCTAssertTrue(result.limited)
        // Nine near-4-MiB tiles plus metadata exceed the 36-MiB allowance.
        XCTAssertLessThan(seen.count, 9)
        XCTAssertGreaterThan(seen.count, 0)
    }

    func testOutsideMercatorDoesNotRequestTiles() async throws {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let provider = LiveVectors()
        let loader = LiveMapLoader(provider: provider, cache: VectorCache(directory: dir))
        _ = try await loader.fill(near: RouteCoordinate(latitude: 89, longitude: 0))
        let seen = await provider.seen
        XCTAssertTrue(seen.isEmpty)
    }
}
