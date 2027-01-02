import XCTest
import NavPlanning
@testable import NavManeuvers

final class RideSessionTests: XCTestCase {
    private func route() throws -> RouteModel {
        let a = try RouteCoordinate(latitude: 0, longitude: 0)
        let b = try RouteCoordinate(latitude: 0, longitude: 0.001)
        let c = try RouteCoordinate(latitude: 0.001, longitude: 0.001)
        return try RouteModel(name: "Test", coordinates: [a,b,c], steps: [
            RouteStep(instruction: "Depart", notice: nil, distance: 111, coordinates: [a,b]),
            RouteStep(instruction: "Turn left onto Hill Road", notice: nil, distance: 111, coordinates: [b,c]),
            RouteStep(instruction: "Arrive at destination", notice: nil, distance: 0, coordinates: [c])
        ], totalDistance: 222, expectedTravelTime: 22)
    }

    func testSilenceSuppressesGuidanceUntilFreshFix() throws {
        let route = try route()
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        var ride = try RideSession(route: route)
        XCTAssertEqual(ride.card(at: start).progress.status, .uncertain)
        let fix = RideFix(coordinate: route.coordinates[0], timestamp: start, accuracy: 5, speed: 10)
        ride.receive(fix, now: start)
        let first = ride.card(at: start)
        XCTAssertEqual(first.maneuver.kind, .left)
        XCTAssertEqual(first.arrival, ride.card(at: start.addingTimeInterval(4)).arrival)
        let later = start.addingTimeInterval(19)
        ride.receive(fix, now: later)
        let stale = ride.card(at: later)
        XCTAssertEqual(stale.progress.status, .uncertain)
        XCTAssertNil(stale.progress.speed)
        XCTAssertNil(stale.maneuver.road)
        XCTAssertEqual(stale.maneuver.kind, .unknown)
        ride.receive(RideFix(coordinate: try RouteCoordinate(latitude: 0.00012, longitude: 0.001), timestamp: later, accuracy: 5, speed: 5), now: later)
        XCTAssertEqual(ride.card(at: later).progress.status, .tracking)
        XCTAssertEqual(ride.card(at: later).maneuver.kind, .arrive)
    }

    func testInvalidAndFutureFixCannotAdvanceTrip() throws {
        let route = try route()
        var ride = try RideSession(route: route)
        let now = Date(timeIntervalSince1970: 0)
        for (accuracy, delta) in [(5.0, 10.0), (Double.nan, 0.0)] {
            ride.receive(RideFix(coordinate: route.coordinates[2], timestamp: now.addingTimeInterval(delta),
                                 accuracy: accuracy, speed: nil), now: now)
            XCTAssertEqual(ride.card(at: now).progress.status, .uncertain)
        }
    }
}
