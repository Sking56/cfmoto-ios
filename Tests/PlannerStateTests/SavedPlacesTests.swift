import Foundation
import NavPlanning
@testable import PlannerState
import XCTest

@MainActor private final class PlacesServices: OriginLocating, DestinationSearching, AvoidanceRouteProviding {
    var preferences: [RouteAvoidances] = []
    let origin = try! RouteCoordinate(latitude: 37.77, longitude: -122.42)

    func locate() async throws -> RouteCoordinate { origin }
    func cancel() {}
    func search(query: String, near: RouteCoordinate?) async throws -> [Destination] { [] }

    func routes(from: RouteCoordinate, to: Destination) async throws -> [RouteModel] {
        try await routes(from: from, to: to, avoidances: .init())
    }

    func routes(from: RouteCoordinate, to: Destination, avoidances: RouteAvoidances) async throws -> [RouteModel] {
        preferences.append(avoidances)
        return [try RouteModel(name: "Test", coordinates: [from, to.coordinate], steps: [],
                               totalDistance: 1000, expectedTravelTime: 100)]
    }
}

@available(macOS 14, *)
final class SavedPlacesTests: XCTestCase {
    private func destination() throws -> Destination {
        try Destination(name: "Library", subtitle: "Main Street",
                        coordinate: RouteCoordinate(latitude: 37.78, longitude: -122.42))
    }

    @MainActor func testHistoryRequiresOptInAndCanBeRemoved() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let services = PlacesServices()
        let model = PlannerModel(locator: services, search: services, directions: services, placesDirectory: dir)
        let place = try destination()
        model.choose(place)
        await model.pending?.value
        XCTAssertTrue(model.recentPlaces.isEmpty)

        model.setRememberRecents(true)
        model.choose(place)
        await model.pending?.value
        XCTAssertEqual(model.recentPlaces, [place])
        let reopened = PlannerModel(locator: services, search: services, directions: services, placesDirectory: dir)
        XCTAssertEqual(reopened.recentPlaces, [place])
        reopened.setRememberRecents(false)
        let cleared = PlannerModel(locator: services, search: services, directions: services, placesDirectory: dir)
        XCTAssertFalse(cleared.rememberRecents)
        XCTAssertTrue(cleared.recentPlaces.isEmpty)
    }

    @MainActor func testSavedShortcutsAndDemoIsolation() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let services = PlacesServices()
        let model = PlannerModel(locator: services, search: services, directions: services, placesDirectory: dir)
        let place = try destination()
        model.savePlace(place)
        model.savePlace(place)
        model.setHome(place)
        model.setWork(place)
        model.toggleDemo()
        XCTAssertTrue(model.savedPlaces.isEmpty)
        XCTAssertNil(model.home)
        model.clearSavedPlaces()
        model.toggleDemo()
        let reopened = PlannerModel(locator: services, search: services, directions: services, placesDirectory: dir)
        XCTAssertEqual(reopened.savedPlaces, [place])
        XCTAssertEqual(reopened.home, place)
        XCTAssertEqual(reopened.work, place)
        reopened.removePlace(place)
        reopened.setHome(nil)
        reopened.clearSavedPlaces()
        XCTAssertTrue(reopened.savedPlaces.isEmpty)
        XCTAssertNil(reopened.work)
    }

    @MainActor func testPreferencesRecalculateAndApplyToReroutes() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let services = PlacesServices()
        let model = PlannerModel(locator: services, search: services, directions: services, placesDirectory: dir)
        let place = try destination()
        model.choose(place)
        await model.pending?.value
        let avoid = RouteAvoidances(tolls: true, highways: true)
        model.setAvoidances(avoid)
        XCTAssertTrue(model.busy)
        XCTAssertEqual(model.state, .idle)
        await model.pending?.value
        XCTAssertEqual(services.preferences.last, avoid)
        _ = try await model.rerouteProvider().routes(from: services.origin, to: place)
        XCTAssertEqual(services.preferences.last, avoid)
        let reopened = PlannerModel(locator: services, search: services, directions: services, placesDirectory: dir)
        XCTAssertEqual(reopened.avoidances, avoid)
    }
}
