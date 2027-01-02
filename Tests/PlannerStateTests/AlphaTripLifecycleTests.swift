import Foundation
import NavPlanning
import PlannerState
import XCTest

// Keeps responses under test control, even after cancellation.
@MainActor
private final class LifecycleRouteProvider: RouteProviding {
    private(set) var destinations: [Destination] = []
    private var pending: [Int: CheckedContinuation<[RouteModel], any Error>] = [:]

    func routes(from: RouteCoordinate, to destination: Destination) async throws -> [RouteModel] {
        let index = destinations.count
        destinations.append(destination)
        return try await withCheckedThrowingContinuation { pending[index] = $0 }
    }

    func complete(_ index: Int, with route: RouteModel) {
        pending.removeValue(forKey: index)?.resume(returning: [route])
    }
}

@available(macOS 14, *)
final class AlphaTripLifecycleTests: XCTestCase {
    private func stop(_ index: Int) throws -> Destination {
        try Destination(name: "Stop \(index)", subtitle: nil,
                        coordinate: RouteCoordinate(latitude: 40 + Double(index) * 0.01, longitude: -75))
    }

    private func route(from: RouteCoordinate, to: Destination) throws -> RouteModel {
        try RouteModel(name: "Leg", coordinates: [from, to.coordinate], steps: [],
                       totalDistance: 1100, expectedTravelTime: 90)
    }

    @MainActor
    private func waitFor(_ condition: @MainActor () -> Bool,
                         file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<2000 {
            if condition() { return }
            await Task.yield()
        }
        XCTAssertTrue(condition(), "Timed out waiting for task", file: file, line: line)
    }

    @MainActor
    func testSavedTripDetourArrivalResumesOriginalLeg() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = try stop(1), second = try stop(2), detour = try stop(3)
        let library = TripLibrary(directory: directory)
        XCTAssertTrue(library.save(name: "Weekend", stops: [first, second]))
        let saved = try XCTUnwrap(TripLibrary(directory: directory).trips.first)
        let trip = TripPlan()
        XCTAssertTrue(trip.load(saved.stops))
        trip.begin(first)

        var gate = ArrivalGate()
        gate.beginChange()
        // An old-leg arrival during the route change must not consume the stop.
        XCTAssertFalse(gate.arrival())
        XCTAssertFalse(gate.acknowledge(accepted: true))
        XCTAssertTrue(trip.beginDetour(to: detour))
        XCTAssertEqual(trip.stops, [detour, first, second])

        XCTAssertTrue(gate.arrival())
        let next = try XCTUnwrap(trip.advance())
        XCTAssertEqual(next, first)
        let provider = LifecycleRouteProvider()
        let planner = NextLegPlanner()
        let leg = try route(from: detour.coordinate, to: first)
        var applied: [RouteModel] = []
        planner.calculate(from: detour.coordinate, to: next, provider: provider) { applied.append($0) }
        await waitFor { provider.destinations.count == 1 }
        XCTAssertEqual(provider.destinations, [first])
        provider.complete(0, with: leg)
        await waitFor { !planner.busy }
        XCTAssertEqual(applied, [leg])
        XCTAssertEqual(trip.stops, [first, second])
        XCTAssertEqual(TripLibrary(directory: directory).trips.first?.stops, [first, second])
    }

    @MainActor
    func testEndDuringNextLegDiscardsLateResponseAndKeepsSavedCopy() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = try stop(1), second = try stop(2), other = try stop(3)
        let library = TripLibrary(directory: directory)
        XCTAssertTrue(library.save(name: "Original", stops: [first, second]))
        let trip = TripPlan()
        XCTAssertTrue(trip.load(try XCTUnwrap(library.trips.first).stops))
        trip.begin(first)
        var gate = ArrivalGate()
        XCTAssertTrue(gate.arrival())
        let next = try XCTUnwrap(trip.advance())
        let provider = LifecycleRouteProvider()
        let planner = NextLegPlanner()
        let late = try route(from: first.coordinate, to: second)
        let fresh = try route(from: first.coordinate, to: other)
        var applied: [RouteModel] = []
        planner.calculate(from: first.coordinate, to: next, provider: provider) { applied.append($0) }
        await waitFor { provider.destinations.count == 1 }

        planner.cancel()
        trip.end()
        XCTAssertFalse(planner.busy)
        XCTAssertFalse(trip.active)
        XCTAssertTrue(trip.stops.isEmpty)
        // Start a different trip before the old provider responds.
        XCTAssertTrue(trip.load([other]))
        trip.begin(other)
        planner.calculate(from: first.coordinate, to: other, provider: provider) { applied.append($0) }
        await waitFor { provider.destinations.count == 2 }
        provider.complete(0, with: late)
        for _ in 0..<30 { await Task.yield() }
        XCTAssertTrue(applied.isEmpty)
        XCTAssertTrue(planner.busy)
        provider.complete(1, with: fresh)
        await waitFor { !planner.busy }
        XCTAssertEqual(applied, [fresh])
        XCTAssertEqual(trip.stops, [other])
        trip.end()
        XCTAssertTrue(trip.stops.isEmpty)
        XCTAssertEqual(TripLibrary(directory: directory).trips.first?.stops, [first, second])
    }
}
