import Foundation
import NavPlanning
@testable import PlannerState
import XCTest

@MainActor private final class AreaServices: OriginLocating, DestinationSearching {
    struct Call: Equatable {
        let query: String
        let center: RouteCoordinate?
    }

    var calls: [Call] = []
    var hold = false
    var result: [Destination] = []
    let starts: AsyncStream<Int>
    private let signal: AsyncStream<Int>.Continuation
    private var waiting: [Int: CheckedContinuation<[Destination], any Error>] = [:]

    init() {
        (starts, signal) = AsyncStream<Int>.makeStream()
    }

    func locate() async throws -> RouteCoordinate { DemoTrip.origin }
    func cancel() {}

    func search(query: String, near: RouteCoordinate?) async throws -> [Destination] {
        let index = calls.count
        calls.append(Call(query: query, center: near))
        if !hold {
            signal.yield(index)
            return result
        }
        // Intentionally ignore cancellation until the test releases the response.
        return try await withCheckedThrowingContinuation { continuation in
            waiting[index] = continuation
            signal.yield(index)
        }
    }

    func complete(_ index: Int, with results: [Destination]) {
        waiting.removeValue(forKey: index)?.resume(returning: results)
    }
}

@available(macOS 14, *)
final class AreaSearchTests: XCTestCase {
    private func point(_ latitude: Double) throws -> RouteCoordinate {
        try RouteCoordinate(latitude: latitude, longitude: -75)
    }

    private func place(_ latitude: Double) throws -> Destination {
        try Destination(name: "Coffee", subtitle: nil, coordinate: point(latitude))
    }

    @MainActor func testScopeRetryTextChangeAndClear() async throws {
        let services = AreaServices()
        services.result = [try place(40)]
        let model = PlannerModel(locator: services, search: services, directions: DemoTrip())
        let first = try point(40)
        let second = try point(41)

        model.searchArea(first) // Empty text does not start a search.
        XCTAssertNil(model.searchCenter)
        model.searchNearby("Coffee", center: first)
        await model.pending?.value
        XCTAssertEqual(model.searchCenter, first)
        XCTAssertEqual(model.query, "Coffee")
        XCTAssertEqual(services.calls, [.init(query: "Coffee", center: first)])

        model.retry()
        await model.pending?.value
        XCTAssertEqual(services.calls.last, .init(query: "Coffee", center: first))

        // An unchanged name must still search when the area changes.
        model.searchArea(second)
        await model.pending?.value
        XCTAssertEqual(model.searchCenter, second)
        XCTAssertEqual(services.calls.last, .init(query: "Coffee", center: second))

        model.clearSearchCenter()
        await model.pending?.value
        XCTAssertNil(model.searchCenter)
        XCTAssertEqual(services.calls.last, .init(query: "Coffee", center: nil))

        model.searchNearby("Coffee", center: first)
        await model.pending?.value
        model.update("Library")
        await model.pending?.value
        XCTAssertNil(model.searchCenter)
        XCTAssertEqual(services.calls.last, .init(query: "Library", center: nil))
    }

    @MainActor func testSelectionAndChangeKeepScope() async throws {
        let services = AreaServices()
        let target = try place(40)
        services.result = [target]
        let model = PlannerModel(locator: services, search: services, directions: DemoTrip())
        let center = try point(40)
        model.searchNearby("Coffee", center: center)
        await model.pending?.value
        model.choose(target)
        model.update("Coffee")
        await model.pending?.value
        XCTAssertEqual(model.destination, target)
        XCTAssertEqual(model.searchCenter, center)
        model.retry()
        await model.pending?.value
        XCTAssertEqual(model.destination, target)
        model.changeDestination()
        XCTAssertNil(model.destination)
        XCTAssertEqual(model.searchCenter, center)
        XCTAssertEqual(model.results, [target])
        XCTAssertEqual(services.calls.count, 1)
    }

    @MainActor func testLateSameNameResponseCannotReplaceNewArea() async throws {
        let services = AreaServices()
        services.hold = true
        let model = PlannerModel(locator: services, search: services)
        let first = try point(40)
        let second = try point(41)
        var starts = services.starts.makeAsyncIterator()

        model.searchNearby("Coffee", center: first)
        let oldTask = model.pending
        let oldIndex = await starts.next()
        model.searchNearby("Coffee", center: second)
        let newIndex = await starts.next()
        let latest = try place(41)
        services.complete(try XCTUnwrap(newIndex), with: [latest])
        await model.pending?.value
        services.complete(try XCTUnwrap(oldIndex), with: [try place(40)])
        await oldTask?.value
        XCTAssertEqual(model.results, [latest])
        XCTAssertEqual(model.searchCenter, second)
        XCTAssertFalse(model.searching)
    }

    @MainActor func testDemoScopedSearchNeverCallsExternalServices() async throws {
        let services = AreaServices()
        let model = PlannerModel(locator: services, search: services)
        model.toggleDemo()
        model.searchNearby("marina", center: try point(40))
        XCTAssertFalse(model.results.isEmpty)
        model.searchArea(try point(41))
        model.retry()
        model.clearSearchCenter()
        XCTAssertNil(model.searchCenter)
        XCTAssertTrue(services.calls.isEmpty)
        model.toggleDemo()
        XCTAssertNil(model.searchCenter)
    }
}
