import XCTest
@testable import NavPlanning

@MainActor private final class RerouteTestClock {
    var time: TimeInterval = 0
}

@MainActor private final class ControlledRerouteProvider: RouteProviding {
    let (starts, signal) = AsyncStream<Void>.makeStream()
    private(set) var calls = 0
    private var pending: [Int: CheckedContinuation<[RouteModel], Error>] = [:]

    func routes(from: RouteCoordinate, to: Destination) async throws -> [RouteModel] {
        let index = calls
        calls += 1
        return try await withCheckedThrowingContinuation {
            pending[index] = $0
            signal.yield(())
        }
    }

    func resolve(_ index: Int, _ result: Result<[RouteModel], Error>) {
        pending.removeValue(forKey: index)?.resume(with: result)
    }
}

final class RerouteCoordinatorTests: XCTestCase {
    @MainActor private func fixture() throws -> (RouteCoordinate, Destination, [RouteModel]) {
        let start = try RouteCoordinate(latitude: 1, longitude: 2)
        let end = try RouteCoordinate(latitude: 1.01, longitude: 2)
        let destination = try Destination(name: "End", subtitle: nil, coordinate: end)
        let routes = try [120.0, 60, 0].map {
            try RouteModel(name: "Route \($0)", coordinates: [start, end], steps: [],
                           totalDistance: 1000, expectedTravelTime: $0)
        }
        return (start, destination, routes)
    }

    @MainActor func testSingleFlightFastestAndThrottle() async throws {
        let (start, destination, routes) = try fixture()
        let provider = ControlledRerouteProvider()
        let clock = RerouteTestClock()
        let coordinator = RerouteCoordinator(provider: provider, timeout: 60_000_000_000,
                                             minimumInterval: 5, now: { clock.time },
                                             sleep: { try await Task.sleep(nanoseconds: $0) })
        let (results, resultSignal) = AsyncStream<RouteModel?>.makeStream()
        var starts = provider.starts.makeAsyncIterator()
        var completions = results.makeAsyncIterator()
        XCTAssertTrue(coordinator.request(from: start, to: destination) { resultSignal.yield($0) })
        XCTAssertFalse(coordinator.request(from: start, to: destination) { _ in XCTFail() })
        _ = await starts.next()
        provider.resolve(0, .success(routes))
        let result = await completions.next()
        XCTAssertEqual(result ?? nil, routes[1])
        clock.time = 4
        XCTAssertFalse(coordinator.request(from: start, to: destination) { _ in XCTFail() })
        clock.time = 5
        XCTAssertTrue(coordinator.request(from: start, to: destination) { resultSignal.yield($0) })
        _ = await starts.next()
        provider.resolve(1, .success([]))
        let empty = await completions.next()
        XCTAssertNotNil(empty as Any?)
        XCTAssertNil(empty ?? nil)
    }

    @MainActor func testCancellationIgnoresLateResponse() async throws {
        let (start, destination, routes) = try fixture()
        let provider = ControlledRerouteProvider()
        let clock = RerouteTestClock()
        let coordinator = RerouteCoordinator(provider: provider, timeout: 60_000_000_000,
                                             minimumInterval: 5, now: { clock.time },
                                             sleep: { try await Task.sleep(nanoseconds: $0) })
        var starts = provider.starts.makeAsyncIterator()
        let (results, signal) = AsyncStream<RouteModel?>.makeStream()
        var completions = results.makeAsyncIterator()
        XCTAssertTrue(coordinator.request(from: start, to: destination) { _ in XCTFail("Cancelled completion") })
        _ = await starts.next()
        coordinator.cancel()
        XCTAssertFalse(coordinator.request(from: start, to: destination) { _ in XCTFail() })
        clock.time = 5
        XCTAssertTrue(coordinator.request(from: start, to: destination) { signal.yield($0) })
        _ = await starts.next()
        provider.resolve(0, .success([routes[0]]))
        provider.resolve(1, .success([routes[1]]))
        let result = await completions.next()
        XCTAssertEqual(result ?? nil, routes[1])
        coordinator.cancel()
    }

    @MainActor func testTimeoutAndFailure() async throws {
        let (start, destination, routes) = try fixture()
        let provider = ControlledRerouteProvider()
        let (ticks, tick) = AsyncStream<Void>.makeStream()
        let coordinator = RerouteCoordinator(provider: provider, timeout: 1, minimumInterval: 0,
                                             now: { 0 }, sleep: { _ in
            for await _ in ticks { return }
            throw CancellationError()
        })
        let (results, signal) = AsyncStream<RouteModel?>.makeStream()
        var completions = results.makeAsyncIterator()
        var starts = provider.starts.makeAsyncIterator()
        XCTAssertTrue(coordinator.request(from: start, to: destination) { signal.yield($0) })
        _ = await starts.next()
        tick.yield(())
        let timeout = await completions.next()
        XCTAssertNotNil(timeout as Any?)
        XCTAssertNil(timeout ?? nil)
        provider.resolve(0, .success(routes))
        XCTAssertTrue(coordinator.request(from: start, to: destination) { signal.yield($0) })
        _ = await starts.next()
        provider.resolve(1, .failure(PlanningError.unavailable))
        let failure = await completions.next()
        XCTAssertNotNil(failure as Any?)
        XCTAssertNil(failure ?? nil)
        coordinator.cancel()
        tick.finish()
    }
}
