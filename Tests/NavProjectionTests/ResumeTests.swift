import Foundation
import NavGeometry
import NavManeuvers
import NavPlanning
import Network
@testable import NavProjection
import XCTest

final class ResumeTests: XCTestCase {
    private let service = NWEndpoint.service(name: "test", type: "_easyconn._tcp", domain: "local.", interface: nil)
    private let deadline = Date(timeIntervalSince1970: 2_000)

    private func makeRoute(name: String = "test") throws -> RouteModel {
        let coordinates = try [0.0, 0.01].map { try RouteCoordinate(latitude: $0, longitude: 0) }
        return try RouteModel(name: name, coordinates: coordinates, steps: [],
                              totalDistance: 1112, expectedTravelTime: 120)
    }

    func testRestoresTrackerAndFiltersWithoutRefreshingFix() throws {
        let route = try makeRoute()
        let now = Date(timeIntervalSince1970: 1_000)
        var original = try GeometrySession(route: route)
        let coordinate = try RouteCoordinate(latitude: 0.004, longitude: 0)
        original.receive(RideFix(coordinate: coordinate, timestamp: now, accuracy: 5, speed: 12),
                         course: 80, now: now)
        let first = original.frame(at: now)
        XCTAssertEqual(first.card.progress.status, .tracking)

        let checkpoint = DashboardCheckpoint(geometry: original, service: service, deadline: deadline, route: route)
        var restored = try checkpoint.restoredGeometry(route: route, service: service, deadline: deadline)
        let next = now.addingTimeInterval(1)
        let expected = original.frame(at: next)
        let actual = restored.frame(at: next)
        XCTAssertEqual(actual.card, expected.card)
        XCTAssertEqual(actual.heading, expected.heading)
        XCTAssertEqual(actual.metersPerPixel, expected.metersPerPixel)
        XCTAssertEqual(actual.ahead, expected.ahead)
        XCTAssertEqual(actual.history, expected.history)

        XCTAssertEqual(restored.frame(at: now.addingTimeInterval(10)).card.progress.status, .tracking)
        XCTAssertEqual(restored.frame(at: now.addingTimeInterval(10.001)).card.progress.status, .uncertain)
        XCTAssertEqual(String(describing: checkpoint), "DashboardCheckpoint")
        XCTAssertEqual(String(reflecting: checkpoint), "DashboardCheckpoint")
    }

    func testRejectsMismatchedContext() throws {
        let route = try makeRoute()
        let checkpoint = DashboardCheckpoint(geometry: try GeometrySession(route: route),
                                             service: service, deadline: deadline, route: route)
        let otherService = NWEndpoint.service(name: "other", type: "_easyconn._tcp", domain: "local.", interface: nil)
        XCTAssertNoThrow(try checkpoint.restoredGeometry(route: route, service: service, deadline: deadline))
        XCTAssertThrowsError(try checkpoint.restoredGeometry(route: makeRoute(name: "other"), service: service, deadline: deadline))
        XCTAssertThrowsError(try checkpoint.restoredGeometry(route: route, service: otherService, deadline: deadline))
        XCTAssertThrowsError(try checkpoint.restoredGeometry(route: route, service: service, deadline: deadline.addingTimeInterval(1)))
        XCTAssertThrowsError(try RideStream(route: route, dashboardService: service, deadline: deadline.addingTimeInterval(1),
                                            checkpoint: checkpoint, update: { _ in }, completed: { _, _ in }))
        XCTAssertNil(RideStats(rendered: 0, sent: 0, streaming: false, card: nil).checkpoint)
    }
}
