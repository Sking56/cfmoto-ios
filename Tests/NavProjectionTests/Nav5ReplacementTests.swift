import Foundation
import NavGeometry
import NavManeuvers
import NavPlanning
@_spi(Testing) import NavProjection
import XCTest

final class Nav5ReplacementTests: XCTestCase {
    func testCandidateMustMatchCurrentFixAndCannotMoveOriginalTracker() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let origin = try RouteCoordinate(latitude: 0, longitude: 0)
        let target = try RouteCoordinate(latitude: 0.01, longitude: 0)
        let point = try RouteCoordinate(latitude: 0.003, longitude: 0.001)
        let original = try RouteModel(name: "A", coordinates: [origin, target], steps: [],
                                      totalDistance: 1112, expectedTravelTime: 120)
        let detour = try RouteModel(name: "B", coordinates: [point, target], steps: [],
                                    totalDistance: 786, expectedTravelTime: 85)
        var geometry = try GeometrySession(route: original)
        let latest = RideFix(coordinate: point, timestamp: now, accuracy: 4, speed: 10)
        geometry.receive(latest, course: 0, now: now)
        XCTAssertEqual(geometry.frame(at: now).card.progress.status, .offRoute)
        for offset in [-1.0, 1.0] {
            let different = RideFix(coordinate: point, timestamp: now.addingTimeInterval(offset),
                                    accuracy: 4, speed: 10)
            XCTAssertNil(geometry.replacement(route: detour, latest: latest, fix: different,
                                               course: 0, now: now.addingTimeInterval(1)))
        }
        XCTAssertNil(geometry.replacement(route: detour, latest: latest, fix: latest,
                                           course: 0, now: now.addingTimeInterval(6)))
        var accepted = try XCTUnwrap(geometry.replacement(route: detour, latest: latest, fix: latest,
                                                          course: 0, now: now))
        XCTAssertEqual(accepted.frame(at: now).card.progress.status, .tracking)
        XCTAssertEqual(geometry.frame(at: now).card.progress.status, .offRoute)
    }
}
