import CoreGraphics
import XCTest
import NavPlanning
import NavManeuvers
import NavGeometry

final class GeometrySessionTests: XCTestCase {
    private func fixture() throws -> RouteModel {
        let a = try RouteCoordinate(latitude: 0, longitude: 0)
        let b = try RouteCoordinate(latitude: 0, longitude: 0.001)
        let c = try RouteCoordinate(latitude: 0.001, longitude: 0.001)
        return try RouteModel(name: "Corner", coordinates: [a,b,c], steps: [
            RouteStep(instruction: "Depart", notice: nil, distance: 111, coordinates: [a,b]),
            RouteStep(instruction: "Turn left onto Demo Road", notice: nil, distance: 111, coordinates: [b,c]),
            RouteStep(instruction: "Arrive at destination", notice: nil, distance: 0, coordinates: [c])
        ], totalDistance: 222, expectedTravelTime: 22)
    }

    func testHeadingUpCornerUsesSameRouteMatchAsInstruction() throws {
        let route = try fixture()
        var session = try GeometrySession(route: route)
        let time = Date(timeIntervalSince1970: 0)
        let point = try RouteCoordinate(latitude: 0, longitude: 0.0006)
        session.receive(RideFix(coordinate: point, timestamp: time, accuracy: 5, speed: 12),
                        course: nil, now: time)
        let frame = session.frame(at: time)
        XCTAssertEqual(frame.heading, 90, accuracy: 0.001)
        XCTAssertEqual(frame.history.last, frame.ahead.first)
        XCTAssertEqual(frame.ahead.first, CGPoint(x: 400, y: 259))
        XCTAssertEqual(frame.card.maneuver.kind, .left)
        let turn = try XCTUnwrap(frame.turn)
        XCTAssertEqual(turn.x, 400, accuracy: 0.01)
        XCTAssertEqual((259 - turn.y) * frame.metersPerPixel, frame.card.progress.distanceToTurn, accuracy: 0.1)
        XCTAssertLessThan(try XCTUnwrap(frame.ahead.last).x, turn.x)
        XCTAssertGreaterThan(try XCTUnwrap(frame.history.first).y, 259)
    }

    func testSilenceExpiredAndOutOfOrderFixesThenRecovery() throws {
        let route = try fixture()
        var session = try GeometrySession(route: route)
        let time = Date(timeIntervalSince1970: 100)
        let fix = RideFix(coordinate: route.coordinates[0], timestamp: time, accuracy: 5, speed: 10)
        XCTAssertTrue(session.frame(at: time).ahead.isEmpty)
        session.receive(fix, course: 90, now: time)
        session.receive(fix, course: 270, now: time)
        let held = session.frame(at: time.addingTimeInterval(10))
        XCTAssertFalse(held.ahead.isEmpty)
        XCTAssertEqual(held.heading, 90)
        let later = time.addingTimeInterval(19)
        session.receive(fix, course: 270, now: later)
        let waiting = session.frame(at: later)
        XCTAssertEqual(waiting.card.progress.status, .uncertain)
        XCTAssertNil(waiting.turn)
        XCTAssertTrue(waiting.ahead.isEmpty && waiting.history.isEmpty)
        session.receive(RideFix(coordinate: route.coordinates[1], timestamp: later, accuracy: 5, speed: 10),
                        course: 0, now: later)
        XCTAssertFalse(session.frame(at: later).ahead.isEmpty)
        let end = later.addingTimeInterval(12)
        session.receive(RideFix(coordinate: route.coordinates[2], timestamp: end, accuracy: 5, speed: 0),
                        course: nil, now: end)
        let arrived = session.frame(at: end)
        XCTAssertEqual(arrived.card.progress.status, .arrived)
        XCTAssertTrue(arrived.ahead.isEmpty)
    }
}
