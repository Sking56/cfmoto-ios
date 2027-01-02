import Foundation
import XCTest
import NavPlanning
import NavManeuvers

final class RideTrackerTests: XCTestCase {
    private func point(_ x: Double, _ y: Double) throws -> RouteCoordinate {
        let degrees = 180 / Double.pi / 6_371_000
        return try RouteCoordinate(latitude: y * degrees, longitude: x * degrees)
    }

    private func route(_ points: [RouteCoordinate], distances: [Double],
                       instructions: [String]) throws -> RouteModel {
        let steps = try zip(distances, instructions).map { distance, instruction in
            try RouteStep(instruction: instruction, notice: nil, distance: distance, coordinates: [])
        }
        return try RouteModel(name: "Fixture", coordinates: points, steps: steps,
                              totalDistance: distances.reduce(0, +),
                              expectedTravelTime: distances.reduce(0, +) / 10)
    }

    private func fix(_ x: Double, _ y: Double, _ time: Double,
                     accuracy: Double = 3, speed: Double? = 10) throws -> RideFix {
        RideFix(coordinate: try point(x, y), timestamp: Date(timeIntervalSince1970: time),
                accuracy: accuracy, speed: speed)
    }

    func testNextTurnAndImplicitArrival() throws {
        let points = try [point(0, 0), point(100, 0), point(100, 100), point(200, 100)]
        let route = try route(points, distances: [100, 100, 100],
                              instructions: ["Depart", "Turn left", "Turn right"])
        var tracker = try RideTracker(route: route)
        let initial = tracker.update(try fix(20, 0, 0))
        XCTAssertEqual(initial.stepIndex, 1)
        XCTAssertEqual(initial.distanceToTurn, 80, accuracy: 1)
        let before = tracker.update(try fix(98, 0, 10))
        XCTAssertEqual(before.stepIndex, 1)
        let after = tracker.update(try fix(100, 10, 12))
        XCTAssertEqual(after.stepIndex, 2)
        let lastTurn = tracker.update(try fix(110, 100, 25))
        XCTAssertEqual(lastTurn.stepIndex, route.steps.count)
        XCTAssertEqual(lastTurn.distanceToTurn, lastTurn.remaining, accuracy: 0.01)
        XCTAssertEqual(lastTurn.secondsRemaining, lastTurn.remaining / 10, accuracy: 0.01)
        XCTAssertEqual(tracker.update(try fix(200, 100, 40)).status, .arrived)
    }

    func testZeroLengthInitialStepSkipsDepartureAndCountsDownToTurn() throws {
        let points = try [point(0, 0), point(805, 0), point(805, 100), point(905, 100)]
        let route = try route(points, distances: [0, 805, 100, 100, 0],
                              instructions: ["Depart", "Continue straight", "Turn left",
                                             "Turn right", "Arrive at destination"])
        var tracker = try RideTracker(route: route)
        let initial = tracker.update(try fix(2, 0, 0))
        XCTAssertEqual(initial.status, .tracking)
        XCTAssertEqual(initial.stepIndex, 2)
        XCTAssertEqual(initial.distanceToTurn, 803, accuracy: 1)
        XCTAssertEqual(initial.formattedDistanceToTurn(units: .imperial), "0.5 mi")

        let moving = tracker.update(try fix(102, 0, 15))
        XCTAssertEqual(moving.stepIndex, 2)
        XCTAssertLessThan(moving.distanceToTurn, initial.distanceToTurn)
        XCTAssertEqual(moving.distanceToTurn, 703, accuracy: 1)

        let crossed = tracker.update(try fix(805, 10, 120))
        XCTAssertEqual(crossed.status, .tracking)
        XCTAssertEqual(crossed.stepIndex, 3)
        XCTAssertEqual(crossed.distanceToTurn, 90, accuracy: 1)
        XCTAssertEqual(crossed.formattedDistanceToTurn(units: .imperial), "295 ft")
    }

    func testExplicitArrivalAndInvalidFixes() throws {
        let route = try route([point(0, 0), point(100, 0)], distances: [100, 0],
                              instructions: ["Depart", "Arrive at destination"])
        var tracker = try RideTracker(route: route)
        let first = tracker.update(try fix(10, 0, 0))
        XCTAssertEqual(first.stepIndex, 1)
        XCTAssertEqual(tracker.update(try fix(80, 0, 0)).status, .uncertain)
        XCTAssertEqual(tracker.update(try fix(80, 0, 1, accuracy: .nan)).status, .uncertain)
        let off = tracker.update(try fix(20, 100, 2))
        XCTAssertEqual(off.status, .offRoute)
        XCTAssertEqual(off.remaining, first.remaining, accuracy: 0.01)
        XCTAssertEqual(tracker.update(try fix(100, 0, 10)).status, .arrived)
    }

    func testReverseAndStationaryNoise() throws {
        let route = try route([point(0, 0), point(300, 0)], distances: [300],
                              instructions: ["Depart"])
        var tracker = try RideTracker(route: route)
        let first = tracker.update(try fix(100, 0, 0, accuracy: 10, speed: 0))
        let noise = tracker.update(try fix(103, 1, 1, accuracy: 10, speed: 0))
        XCTAssertEqual(noise.remaining, first.remaining, accuracy: 0.01)
        XCTAssertEqual(tracker.update(try fix(50, 0, 5)).status, .wrongWay)
        XCTAssertEqual(tracker.update(try fix(120, 0, 10)).status, .tracking)
    }

    func testCrossingPrefersContinuousSegment() throws {
        let points = try [point(-100, 0), point(100, 0), point(100, 100),
                          point(0, 100), point(0, -100)]
        let route = try route(points, distances: [200, 100, 100, 200],
                              instructions: ["Depart", "Turn left", "Turn left", "Turn left"])
        var tracker = try RideTracker(route: route)
        _ = tracker.update(try fix(-80, 0, 0))
        let crossing = tracker.update(try fix(0, 0, 10))
        XCTAssertEqual(crossing.status, .tracking)
        XCTAssertEqual(crossing.remaining, 500, accuracy: 2)
        XCTAssertEqual(crossing.stepIndex, 1)
    }

    func testDegenerateRouteRejected() throws {
        let p = try point(0, 0)
        let route = try route([p, p], distances: [0], instructions: ["Depart"])
        XCTAssertThrowsError(try RideTracker(route: route))
    }
}
