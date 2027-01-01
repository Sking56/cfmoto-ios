import XCTest
@testable import NavPlanning

@MainActor private final class TestRoutes: RouteProviding {
    var delayed: CheckedContinuation<[RouteModel], Never>?
    var started: (() -> Void)?
    var choices = [RouteModel]()

    func routes(from: RouteCoordinate, to: Destination) async throws -> [RouteModel] {
        if to.name == "Old" {
            return await withCheckedContinuation {
                delayed = $0
                started?()
            }
        }
        return choices
    }
}

final class RoutePlannerTests: XCTestCase {
    @MainActor func testLateRouteDoesNotOverrideSelection() async throws {
        let origin = try RouteCoordinate(latitude: 1, longitude: 2)
        let end = try RouteCoordinate(latitude: 1.01, longitude: 2)
        let old = try Destination(name: "Old", subtitle: nil, coordinate: origin)
        let destination = try Destination(name: "New", subtitle: nil, coordinate: end)
        let provider = TestRoutes()
        let planner = RoutePlanner(provider: provider)
        let (signals, signal) = AsyncStream<Void>.makeStream()
        provider.started = { signal.yield(()) }
        let first = Task { await planner.calculate(from: origin, to: old) }
        for await _ in signals { break }
        XCTAssertEqual(planner.state, .calculating(old))
        provider.choices = try ["Main", "Scenic"].map {
            try RouteModel(name: $0, coordinates: [origin, end], steps: [],
                           totalDistance: 1200, expectedTravelTime: 150)
        }
        await planner.calculate(from: origin, to: destination)
        XCTAssertEqual(planner.state, .ready(destination, provider.choices, selectedIndex: 0))
        try planner.select(index: 1)
        XCTAssertThrowsError(try planner.select(index: 2))
        provider.delayed?.resume(returning: [])
        await first.value
        XCTAssertEqual(planner.state, .ready(destination, provider.choices, selectedIndex: 1))
        planner.clear()
        XCTAssertEqual(planner.state, .idle)
        XCTAssertThrowsError(try planner.select(index: 0))
    }

    @MainActor func testEmptyResponseCannotBeSelected() async throws {
        let origin = try RouteCoordinate(latitude: 0, longitude: 0)
        let destination = try Destination(name: "Nearby", subtitle: nil, coordinate: origin)
        let planner = RoutePlanner(provider: TestRoutes())
        await planner.calculate(from: origin, to: destination)
        XCTAssertEqual(planner.state, .failed(.unavailable))
        XCTAssertThrowsError(try planner.select(index: 0))
    }
}
