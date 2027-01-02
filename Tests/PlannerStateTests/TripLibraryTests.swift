import Foundation
import NavPlanning
@testable import PlannerState
import XCTest

@available(macOS 14, *)
final class TripLibraryTests: XCTestCase {
    private func place(_ n: Int) throws -> Destination {
        try Destination(name: "Stop \(n)", subtitle: "Street \(n)",
                        coordinate: RouteCoordinate(latitude: 37 + Double(n) * 0.001, longitude: -122))
    }

    @MainActor func testExplicitSaveRoundTripAndDelete() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let library = TripLibrary(directory: dir)
        XCTAssertNil(library.issue)
        XCTAssertTrue(library.trips.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path))
        let stops = try [place(1), place(2)]
        XCTAssertTrue(library.save(name: "  Coast  ", stops: stops))
        let id = try XCTUnwrap(library.trips.first?.id)
        let reopened = TripLibrary(directory: dir)
        XCTAssertEqual(reopened.trips.first?.name, "Coast")
        XCTAssertEqual(reopened.trips.first?.stops, stops)
        XCTAssertEqual(reopened.trips.first?.id, id)
        XCTAssertTrue(reopened.delete(id: id))
        XCTAssertTrue(TripLibrary(directory: dir).trips.isEmpty)
        XCTAssertFalse(reopened.delete(id: id))
    }

    @MainActor func testValidationAndCapacity() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let library = TripLibrary(directory: dir)
        let a = try place(1), b = try place(2)
        XCTAssertFalse(library.save(name: " ", stops: [a]))
        XCTAssertFalse(library.save(name: String(repeating: "x", count: 81), stops: [a]))
        XCTAssertFalse(library.save(name: "Trip", stops: []))
        XCTAssertFalse(library.save(name: "Trip", stops: [a, a]))
        XCTAssertFalse(library.save(name: "Trip", stops: Array(repeating: [a, b], count: 5).flatMap { $0 }))
        for i in 0..<12 { XCTAssertTrue(library.save(name: "Trip \(i)", stops: [a, b, a])) }
        XCTAssertFalse(library.save(name: "Extra", stops: [a]))
        XCTAssertEqual(TripLibrary(directory: dir).trips.count, 12)
    }

    @MainActor func testCorruptionIsNeverOverwritten() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let library = TripLibrary(directory: dir)
        XCTAssertTrue(library.save(name: "Trip", stops: [try place(1)]))
        let id = try XCTUnwrap(library.trips.first?.id)
        let file = dir.appendingPathComponent("trips.json")
        let corrupt = Data("{broken".utf8)
        try corrupt.write(to: file)
        XCTAssertFalse(library.save(name: "Other", stops: [try place(2)]))
        XCTAssertFalse(library.delete(id: id))
        XCTAssertEqual(try Data(contentsOf: file), corrupt)
        let reopened = TripLibrary(directory: dir)
        XCTAssertNotNil(reopened.issue)
        XCTAssertFalse(reopened.save(name: "Other", stops: [try place(2)]))
        XCTAssertEqual(try Data(contentsOf: file), corrupt)
    }

    @MainActor func testOversizedFileIsPreserved() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("trips.json")
        let oversized = Data(repeating: 32, count: 256 * 1024 + 1)
        try oversized.write(to: file)
        let library = TripLibrary(directory: dir)
        XCTAssertNotNil(library.issue)
        XCTAssertFalse(library.save(name: "Trip", stops: [try place(1)]))
        XCTAssertEqual(try Data(contentsOf: file), oversized)
    }
}
