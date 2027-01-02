import Foundation
import NavPlanning
@testable import PlannerState
import XCTest

@MainActor
private final class NextLegTestProvider: RouteProviding {
    let starts: AsyncStream<Int>
    private let started: AsyncStream<Int>.Continuation
    private var responses: [Int: CheckedContinuation<[RouteModel], any Error>] = [:]
    private var count = 0

    init() {
        (starts, started) = AsyncStream<Int>.makeStream()
    }

    func routes(from: RouteCoordinate, to: Destination) async throws -> [RouteModel] {
        let index = count
        count += 1
        // Deliberately ignore cancellation to exercise late responses.
        return try await withCheckedThrowingContinuation { continuation in
            responses[index] = continuation
            started.yield(index)
        }
    }

    func complete(_ index: Int, _ result: Result<[RouteModel], any Error>) {
        responses.removeValue(forKey: index)?.resume(with: result)
    }
}

@available(macOS 14, *)
final class NextLegPlannerTests: XCTestCase {
    private func fixture() throws -> (RouteCoordinate, Destination, RouteModel) {
        let start = try RouteCoordinate(latitude: 40, longitude: -75)
        let end = try RouteCoordinate(latitude: 40.01, longitude: -75)
        let destination = try Destination(name: "Next stop", subtitle: nil, coordinate: end)
        let route = try RouteModel(name: "Usable", coordinates: [start, end], steps: [],
                                   totalDistance: 1100, expectedTravelTime: 90)
        return (start, destination, route)
    }

    @MainActor
    private func until(_ condition: @MainActor () -> Bool,
                       file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<1000 {
            if condition() { return }
            await Task.yield()
        }
        XCTAssertTrue(condition(), file: file, line: line)
    }

    @MainActor
    func testSupersededResponseCannotApplyAndFirstUsableWins() async throws {
        let (start, destination, route) = try fixture()
        let unusable = try RouteModel(name: "Empty", coordinates: [start, start], steps: [],
                                      totalDistance: 0, expectedTravelTime: 0)
        let provider = NextLegTestProvider()
        let planner = NextLegPlanner()
        var applied: [RouteModel] = []
        var starts = provider.starts.makeAsyncIterator()
        planner.calculate(from: start, to: destination, provider: provider) { applied.append($0) }
        let first = await starts.next()
        XCTAssertEqual(first, 0)
        planner.calculate(from: start, to: destination, provider: provider) { applied.append($0) }
        let second = await starts.next()
        XCTAssertEqual(second, 1)
        provider.complete(0, .success([route]))
        for _ in 0..<20 { await Task.yield() }
        XCTAssertTrue(planner.busy)
        XCTAssertTrue(applied.isEmpty)
        provider.complete(1, .success([unusable, route]))
        await until { !planner.busy }
        XCTAssertEqual(applied, [route])
        XCTAssertNil(planner.issue)
    }

    @MainActor
    func testTimeoutDoesNotWaitForUncooperativeProvider() async throws {
        let (start, destination, route) = try fixture()
        let provider = NextLegTestProvider()
        let (signals, signal) = AsyncStream<Void>.makeStream()
        let planner = NextLegPlanner {
            for await _ in signals { return }
            throw CancellationError()
        }
        var applied = false
        var starts = provider.starts.makeAsyncIterator()
        planner.calculate(from: start, to: destination, provider: provider) { _ in applied = true }
        let first = await starts.next()
        XCTAssertEqual(first, 0)
        signal.yield(())
        await until { !planner.busy }
        XCTAssertNotNil(planner.issue)
        provider.complete(0, .success([route]))
        for _ in 0..<20 { await Task.yield() }
        XCTAssertFalse(applied)
        signal.finish()
    }

    @MainActor
    func testCancelFailureAndRetry() async throws {
        let (start, destination, route) = try fixture()
        let provider = NextLegTestProvider()
        let planner = NextLegPlanner()
        var starts = provider.starts.makeAsyncIterator()
        var applied: [RouteModel] = []
        planner.calculate(from: start, to: destination, provider: provider) { applied.append($0) }
        _ = await starts.next()
        planner.cancel()
        provider.complete(0, .success([route]))
        for _ in 0..<20 { await Task.yield() }
        XCTAssertFalse(planner.busy)
        XCTAssertNil(planner.issue)
        XCTAssertTrue(applied.isEmpty)

        planner.calculate(from: start, to: destination, provider: provider) { applied.append($0) }
        _ = await starts.next()
        provider.complete(1, .failure(PlanningError.unavailable))
        await until { !planner.busy }
        XCTAssertNotNil(planner.issue)
        planner.calculate(from: start, to: destination, provider: provider) { applied.append($0) }
        _ = await starts.next()
        provider.complete(2, .success([]))
        await until { !planner.busy }
        XCTAssertNotNil(planner.issue)
        planner.calculate(from: start, to: destination, provider: provider) { applied.append($0) }
        _ = await starts.next()
        provider.complete(3, .success([route]))
        await until { !planner.busy }
        XCTAssertEqual(applied, [route])
        XCTAssertNil(planner.issue)
    }
}
