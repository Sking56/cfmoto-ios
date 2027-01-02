import Foundation
import NavGeometry
import NavManeuvers
import NavPlanning
@testable import NavProjection
import Network
import XCTest

final class RouteReplacementTests: XCTestCase {
    private func route(_ name: String) throws -> RouteModel {
        let coordinates = try [0.0, 0.01].map { try RouteCoordinate(latitude: $0, longitude: 0) }
        return try RouteModel(name: name, coordinates: coordinates, steps: [],
                              totalDistance: 1112, expectedTravelTime: 120)
    }

    func testCheckpointExposesActiveRoute() throws {
        let active = try route("replacement")
        let service = NWEndpoint.service(name: "test", type: "_easyconn._tcp", domain: "local.", interface: nil)
        let checkpoint = DashboardCheckpoint(geometry: try GeometrySession(route: active),
                                             service: service, deadline: Date(), route: active)
        XCTAssertEqual(checkpoint.activeRoute, active)
    }

    func testReplacementRequiresActiveDashboard() throws {
        let rejected = expectation(description: "replacement rejected")
        let original = try route("original")
        let stream = try RideStream(route: original, code: "ABCDEF", deadline: Date().addingTimeInterval(60),
                                    movingRoute: true, update: { _ in }, completed: { _, _ in })
        let fix = RideFix(coordinate: try RouteCoordinate(latitude: 0.004, longitude: 0),
                          timestamp: Date(), accuracy: 5, speed: 10)
        stream.replaceRoute(try route("replacement"), fix: fix, course: 90) { accepted in
            XCTAssertFalse(accepted)
            rejected.fulfill()
        }
        wait(for: [rejected], timeout: 2)
    }

    func testStatsExposeOptionalFix() throws {
        let fix = RideFix(coordinate: try RouteCoordinate(latitude: 0.004, longitude: 0),
                          timestamp: Date(), accuracy: 5, speed: nil)
        XCTAssertNil(RideStats(rendered: 0, sent: 0, streaming: false, card: nil).fix)
        XCTAssertEqual(RideStats(rendered: 1, sent: 0, streaming: false, card: nil, fix: fix).fix, fix)
    }
}
