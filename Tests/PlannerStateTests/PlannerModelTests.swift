import XCTest
import NavPlanning
@testable import PlannerState

@MainActor private final class FakeServices: OriginLocating, DestinationSearching {
    var locations = 0
    var searches = 0
    var fail = false
    func locate() async throws -> RouteCoordinate {
        locations += 1
        if fail { throw PlanningError.unavailable }
        return DemoTrip.origin
    }
    func cancel() {}
    func search(query: String, near: RouteCoordinate?) async throws -> [Destination] {
        searches += 1
        return DemoTrip.places
    }
}

@available(macOS 14, *)
final class PlannerModelTests: XCTestCase {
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
