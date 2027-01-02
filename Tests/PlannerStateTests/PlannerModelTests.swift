import XCTest
import NavPlanning
@testable import PlannerState

@MainActor private final class FakeServices: OriginLocating, DestinationSearching {
    var locations = 0
    var searches = 0
    var fail = false
    var places = DemoTrip.places
    var queries: [String] = []
    func locate() async throws -> RouteCoordinate {
        locations += 1
        if fail { throw PlanningError.unavailable }
        return DemoTrip.origin
    }
    func cancel() {}
    func search(query: String, near: RouteCoordinate?) async throws -> [Destination] {
        searches += 1
        queries.append(query)
        return places
    }
}

@MainActor private final class RecordingDirections: RouteProviding {
    var destinations: [Destination] = []

    func routes(from: RouteCoordinate, to: Destination) async throws -> [RouteModel] {
        destinations.append(to)
        return try await DemoTrip().routes(from: from, to: to)
    }
}

@available(macOS 14, *)
final class PlannerModelTests: XCTestCase {
    @MainActor func testSameNameSelectionChangeRetryAndCancel() async throws {
        let first = try Destination(name: "Starbucks", subtitle: "100 Main Street",
                                    coordinate: RouteCoordinate(latitude: 40, longitude: -75))
        let second = try Destination(name: "Starbucks", subtitle: "200 Main Street",
                                     coordinate: RouteCoordinate(latitude: 40.01, longitude: -75))
        let fake = FakeServices()
        fake.places = [first, second]
        let directions = RecordingDirections()
        let model = PlannerModel(locator: fake, search: fake, directions: directions)
        model.update("Starbucks")
        await model.pending?.value
        XCTAssertEqual(model.results, [first, second])

        model.choose(second)
        model.update("Starbucks") // Late field binding write during selection.
        await model.pending?.value
        XCTAssertEqual(model.destination, second)
        XCTAssertEqual(directions.destinations, [second])
        guard case .ready(let routed, let routes, _) = model.state else { return XCTFail() }
        XCTAssertEqual(routed, second)
        XCTAssertEqual(routes.first?.coordinates.last, second.coordinate)
        model.update("Starbucks ")
        XCTAssertEqual(model.destination, second)
        XCTAssertEqual(model.query, "Starbucks")
        XCTAssertEqual(fake.queries, ["Starbucks"])

        model.retry()
        await model.pending?.value
        XCTAssertEqual(directions.destinations, [second, second])
        XCTAssertEqual(fake.searches, 1)
        model.changeDestination()
        XCTAssertNil(model.destination)
        XCTAssertEqual(model.query, "Starbucks")
        XCTAssertEqual(model.results, [first, second])
        XCTAssertEqual(fake.searches, 1)

        model.choose(first)
        let pending = model.pending
        model.cancel()
        await pending?.value
        XCTAssertNil(model.destination)
        XCTAssertEqual(model.state, .idle)
        XCTAssertTrue(model.results.isEmpty)
        XCTAssertFalse(model.busy)
        model.update("coffee")
        await model.pending?.value
        XCTAssertEqual(fake.queries, ["Starbucks", "coffee"])
    }

    @MainActor func testChangeDestinationWhileSelectionPending() async throws {
        let fake = FakeServices()
        let directions = RecordingDirections()
        let model = PlannerModel(locator: fake, search: fake, directions: directions)
        model.update("park")
        await model.pending?.value
        let original = model.results
        model.choose(try XCTUnwrap(original.first))
        let pending = model.pending
        model.changeDestination()
        await pending?.value
        XCTAssertNil(model.destination)
        XCTAssertEqual(model.query, "park")
        XCTAssertEqual(model.results, original)
        XCTAssertEqual(model.state, .idle)
        XCTAssertFalse(model.busy)
        XCTAssertEqual(fake.searches, 1)
        XCTAssertTrue(directions.destinations.isEmpty)
    }

    @MainActor func testDemoNeverRequestsSearchOrLocation() async throws {
        let fake = FakeServices()
        let model = PlannerModel(locator: fake, search: fake)
        model.toggleDemo()
        XCTAssertEqual(model.results.count, 2)
        model.update("marina")
        let target = try XCTUnwrap(model.results.first)
        model.choose(target)
        await model.pending?.value
        model.select(1)
        model.startRide()
        XCTAssertTrue(model.previewing)
        model.select(0)
        guard case .ready(target, let routes, 1) = model.state else { return XCTFail() }
        XCTAssertEqual(routes[1].coordinates.last, target.coordinate)
        XCTAssertFalse(routes[1].steps.isEmpty)
        model.cancel()
        XCTAssertEqual(model.state, .idle)
        XCTAssertFalse(model.previewing)
        XCTAssertNil(model.origin)
        XCTAssertEqual(fake.locations, 0)
        XCTAssertEqual(fake.searches, 0)
    }

    @MainActor func testLocationFailureAndRetry() async throws {
        let fake = FakeServices()
        fake.fail = true
        let model = PlannerModel(locator: fake, search: fake, directions: DemoTrip())
        model.update("park")
        await model.pending?.value
        XCTAssertEqual(fake.locations, 0)
        model.choose(try XCTUnwrap(model.results.first))
        await model.pending?.value
        XCTAssertNotNil(model.error)
        XCTAssertFalse(model.busy)
        fake.fail = false
        model.retry()
        await model.pending?.value
        XCTAssertNil(model.error)
        guard case .ready = model.state else { return XCTFail() }
        XCTAssertEqual(fake.locations, 2)
        XCTAssertEqual(fake.searches, 1)
    }

    @MainActor func testChangingModeCancelsPendingSearch() async throws {
        let fake = FakeServices()
        let model = PlannerModel(locator: fake, search: fake)
        model.update("park")
        let task = model.pending
        model.toggleDemo()
        await task?.value
        XCTAssertEqual(fake.searches, 0)
        XCTAssertEqual(model.results.count, 2)
        model.toggleDemo()
        XCTAssertTrue(model.results.isEmpty)
        XCTAssertFalse(model.searching)
    }
}
