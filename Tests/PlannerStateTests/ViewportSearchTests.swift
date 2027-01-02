import Foundation
import NavPlanning
@testable import PlannerState
import XCTest

@MainActor private final class ViewportServices: OriginLocating, AreaDestinationSearching {
    var hints: [RouteCoordinate?] = []
    var areas: [SearchArea] = []
    var results: [Destination] = []

    func locate() async throws -> RouteCoordinate { DemoTrip.origin }
    func cancel() {}

    func search(query: String, near: RouteCoordinate?) async throws -> [Destination] {
        hints.append(near)
        return results
    }

    func search(query: String, in area: SearchArea) async throws -> [Destination] {
        areas.append(area)
        // Return out-of-region results too, to exercise the defensive filter.
        return results
    }
}

@available(macOS 14, *)
final class ViewportSearchTests: XCTestCase {
    private func point(_ lat: Double, _ lon: Double) throws -> RouteCoordinate {
        try RouteCoordinate(latitude: lat, longitude: lon)
    }

    private func place(_ name: String, _ lat: Double, _ lon: Double) throws -> Destination {
        try Destination(name: name, subtitle: nil, coordinate: point(lat, lon))
    }

    @MainActor func testViewportFiltersAcrossDateLineAndRetryPreservesArea() async throws {
        let services = ViewportServices()
        let east = try place("East", 0, 179.8)
        let west = try place("West", 0, -179.8)
        let outside = try place("Outside", 0, 179)
        services.results = [east, west, outside]
        let model = PlannerModel(locator: services, search: services)
        model.update("Coffee")
        await model.pending?.value
        let area = try XCTUnwrap(SearchArea(center: point(0, 180), latitudeDelta: 1, longitudeDelta: 1))
        model.searchViewport(area)
        await model.pending?.value
        XCTAssertEqual(model.results, [east, west])
        XCTAssertEqual(model.searchedArea, area)
        XCTAssertEqual(model.searchCenter, area.center)
        XCTAssertEqual(services.areas, [area])
        model.retry()
        await model.pending?.value
        XCTAssertEqual(services.areas, [area, area])
        model.clearSearchCenter()
        await model.pending?.value
        XCTAssertNil(model.searchedArea)
        XCTAssertNil(model.searchCenter)
        model.biasIfUnscoped(try point(1, 1))
        XCTAssertEqual(services.hints.count, 2)
    }

    @MainActor func testImplicitBiasOnceAndDistantAddressPreserved() async throws {
        let services = ViewportServices()
        let far = try place("Distant address", 40, -75)
        let close = try place("Close", 0.001, 0)
        let closer = try place("Closer", 0.0001, 0)
        services.results = [far, close, closer]
        let model = PlannerModel(locator: services, search: services)
        let origin = try point(0, 0)
        model.update("Address")
        await model.pending?.value
        model.biasIfUnscoped(origin)
        await model.pending?.value
        XCTAssertNil(model.searchCenter)
        XCTAssertNil(model.searchedArea)
        XCTAssertEqual(model.results, [closer, close, far])
        model.biasIfUnscoped(try point(1, 1))
        XCTAssertEqual(services.hints.count, 2)
        model.retry()
        await model.pending?.value
        XCTAssertEqual(services.hints.last!, origin)
        model.update("New address", near: origin)
        await model.pending?.value
        model.biasIfUnscoped(try point(2, 2))
        XCTAssertEqual(services.hints.count, 4)
    }

    @MainActor func testLateBiasDoesNotOverrideExplicitOrClearedScope() async throws {
        let services = ViewportServices()
        let model = PlannerModel(locator: services, search: services)
        let a = try point(0, 0)
        let b = try point(1, 1)
        model.update("Coffee")
        model.searchArea(a)
        model.biasIfUnscoped(b)
        await model.pending?.value
        XCTAssertEqual(model.searchCenter, a)
        model.clearSearchCenter()
        model.biasIfUnscoped(b)
        await model.pending?.value
        XCTAssertNil(model.searchCenter)
        XCTAssertEqual(services.hints.count, 2)
        model.update("Library")
        model.clearSearchCenter()
        model.biasIfUnscoped(b)
        await model.pending?.value
        XCTAssertEqual(services.hints.count, 3)
        XCTAssertNil(services.hints.last!)
        model.toggleDemo()
        model.update("marina")
        model.biasIfUnscoped(b)
        XCTAssertEqual(services.hints.count, 3)
    }

    func testAreaValidationAndPolarBounds() throws {
        let center = try point(89.9, -180)
        XCTAssertNil(SearchArea(center: center, latitudeDelta: .nan, longitudeDelta: 1))
        XCTAssertNil(SearchArea(center: center, latitudeDelta: 0, longitudeDelta: 1))
        XCTAssertNil(SearchArea(center: center, latitudeDelta: 1, longitudeDelta: 361))
        let area = try XCTUnwrap(SearchArea(center: center, latitudeDelta: 1, longitudeDelta: 2))
        XCTAssertEqual(area.north, 90)
        XCTAssertTrue(area.contains(try point(90, 179.5)))
        XCTAssertFalse(area.contains(try point(89, 179.5)))
        XCTAssertFalse(area.contains(try point(89.9, 178)))
    }
}
