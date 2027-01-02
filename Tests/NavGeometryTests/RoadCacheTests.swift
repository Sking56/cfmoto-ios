import Foundation
import NavGeometry
import XCTest

final class RoadCacheTests: XCTestCase {
    private func directory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    func testPersistenceExpiryAndCorruption() async throws {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = RoadCache(directory: dir)
        let cell = RoadCell(x: -6150, y: 1850)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let payload = Data("road response".utf8)
        try await cache.store(payload, for: cell, now: now)

        let reopened = RoadCache(directory: dir)
        let fresh = await reopened.load(cell, now: now.addingTimeInterval(7 * 86400 - 1))
        XCTAssertEqual(fresh, payload)
        let expired = await reopened.load(cell, now: now.addingTimeInterval(7 * 86400))
        XCTAssertNil(expired)

        try await cache.store(payload, for: cell, now: now)
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        let file = try XCTUnwrap(files.first { $0.pathExtension == "roadcache" })
        XCTAssertEqual(file.deletingPathExtension().lastPathComponent.count, 64)
        var damaged = try Data(contentsOf: file)
        damaged[damaged.count - 1] ^= 0xff
        try damaged.write(to: file, options: .atomic)
        let corrupt = await reopened.load(cell, now: now)
        XCTAssertNil(corrupt)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testEvictsOldestAndClearLeavesUnrelatedFiles() async throws {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = RoadCache(directory: dir)
        let cells = (0..<3).map { RoadCell(x: -6100 + $0, y: 1800) }
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let payload = Data(repeating: 42, count: 11 * 1024 * 1024)
        for i in cells.indices {
            try await cache.store(payload, for: cells[i], now: now.addingTimeInterval(Double(i)))
        }
        let at = now.addingTimeInterval(3)
        let oldest = await cache.load(cells[0], now: at)
        let middle = await cache.load(cells[1], now: at)
        let newest = await cache.load(cells[2], now: at)
        XCTAssertNil(oldest)
        XCTAssertEqual(middle?.count, payload.count)
        XCTAssertEqual(newest?.count, payload.count)

        let unrelated = dir.appendingPathComponent("keep.txt")
        try Data([1]).write(to: unrelated)
        try await cache.clear()
        let cleared = await cache.load(cells[2], now: at)
        XCTAssertNil(cleared)
        XCTAssertTrue(FileManager.default.fileExists(atPath: unrelated.path))
    }

    func testOversizedEntryDoesNotReplaceExistingData() async throws {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = RoadCache(directory: dir)
        let cell = RoadCell(x: -6000, y: 1900)
        let now = Date()
        let original = Data([1, 2, 3])
        try await cache.store(original, for: cell, now: now)
        do {
            try await cache.store(Data(repeating: 0, count: 32 * 1024 * 1024), for: cell, now: now)
            XCTFail("Expected an oversized entry to be rejected")
        } catch {}
        let retained = await cache.load(cell, now: now)
        XCTAssertEqual(retained, original)
    }
}
