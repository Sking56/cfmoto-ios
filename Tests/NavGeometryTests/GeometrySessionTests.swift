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

extension GeometrySessionTests {
    func testParkingLotKeepsRouteInViewWithoutSnappingOrGivingTurn() throws {
        let route = try fixture()
        var session = try GeometrySession(route: route)
        let time = Date(timeIntervalSince1970: 100)
        let parking = try RouteCoordinate(latitude: -0.0007, longitude: 0)
        func update(_ point: RouteCoordinate, seconds: Double) -> GeometryFrame {
            let now = time.addingTimeInterval(seconds)
            session.receive(RideFix(coordinate: point, timestamp: now, accuracy: 5, speed: 2),
                            course: 180, now: now)
            return session.frame(at: now)
        }
        for second in [0.0, 3, 6, 10] {
            let entry = update(parking, seconds: second)
            XCTAssertEqual(entry.card.progress.status, .offRoute)
            XCTAssertTrue(entry.approachingStart)
            XCTAssertNil(entry.turn)
            let line = try XCTUnwrap(entry.ahead.first)
            XCTAssertTrue(CGRect(x: 0, y: 84, width: 800, height: 258).contains(line))
            XCTAssertGreaterThan(hypot(line.x - 400, line.y - 259), 20)
        }
        for second in [12.0, 13] {
            let joined = update(route.coordinates[0], seconds: second)
            XCTAssertEqual(joined.card.progress.status, .tracking)
            XCTAssertFalse(joined.approachingStart)
        }
        let deviation = update(parking, seconds: 15)
        XCTAssertFalse(deviation.approachingStart)
        XCTAssertFalse(deviation.ahead.isEmpty)
        XCTAssertNil(deviation.turn)
        let expired = session.frame(at: time.addingTimeInterval(26))
        XCTAssertEqual(expired.card.progress.status, .uncertain)
        XCTAssertTrue(expired.ahead.isEmpty)
    }
}

extension GeometrySessionTests {
    func testCameraDoesNotDelayGuidanceOrMoveTheIntersection() throws {
        let a = try RouteCoordinate(latitude: 0, longitude: 0)
        let b = try RouteCoordinate(latitude: 0, longitude: 0.001)
        let c = try RouteCoordinate(latitude: 0.0005, longitude: 0.001)
        let d = try RouteCoordinate(latitude: 0.0005, longitude: 0.002)
        let route = try RouteModel(name: "Two turns", coordinates: [a,b,c,d], steps: [
            RouteStep(instruction: "Depart", notice: nil, distance: 100, coordinates: [a,b]),
            RouteStep(instruction: "Turn left onto Oak", notice: nil, distance: 50, coordinates: [b,c]),
            RouteStep(instruction: "Turn right onto Pine", notice: nil, distance: 100, coordinates: [c,d])
        ], totalDistance: 250, expectedTravelTime: 20)
        let time = Date(timeIntervalSince1970: 1000)
        var session = try GeometrySession(route: route)
        session.receive(RideFix(coordinate: a, timestamp: time, accuracy: 3, speed: 12), course: 90, now: time)
        let start = session.frame(at: time)
        XCTAssertEqual(start.followingManeuver?.kind, .right)
        XCTAssertEqual(try XCTUnwrap(start.followingDistance), 55.6, accuracy: 0.2)
        let fix = time.addingTimeInterval(1)
        let point = try RouteCoordinate(latitude: 0, longitude: 0.0001)
        session.receive(RideFix(coordinate: point, timestamp: fix, accuracy: 3, speed: 12), course: 90, now: fix)
        let early = session.frame(at: fix)
        let mid = session.frame(at: fix.addingTimeInterval(0.35))
        let settled = session.frame(at: fix.addingTimeInterval(0.8))
        XCTAssertLessThan(early.card.progress.distanceToTurn, start.card.progress.distanceToTurn)
        XCTAssertEqual(early.card.progress, settled.card.progress)
        func marker(_ frame: GeometryFrame) throws -> Double {
            let turn = try XCTUnwrap(frame.turn)
            XCTAssertTrue(frame.ahead.contains { hypot($0.x - turn.x, $0.y - turn.y) < 0.1 })
            return (259 - turn.y) * frame.metersPerPixel
        }
        XCTAssertGreaterThan(try marker(early), try marker(mid))
        XCTAssertGreaterThan(try marker(mid), try marker(settled))
        XCTAssertEqual(try marker(settled), settled.card.progress.distanceToTurn, accuracy: 0.1)
        XCTAssertNil(session.frame(at: fix.addingTimeInterval(11)).followingManeuver)
    }
}
