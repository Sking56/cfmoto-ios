import Foundation
import NavGeometry
import NavManeuvers
import XCTest

final class AdaptiveZoomTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    func testDefaultArgumentsPreserveLegacyResponse() {
        var legacy = ViewportFilter()
        var explicit = ViewportFilter()
        for second in 0..<30 {
            let distance = Double(max(0, 600 - second * 25))
            let time = start.addingTimeInterval(Double(second))
            XCTAssertEqual(legacy.update(speed: 20, distanceToTurn: distance, time: time),
                           explicit.update(speed: 20, distanceToTurn: distance, time: time,
                                           kind: nil, followingDistance: nil), accuracy: 0.000001)
        }
    }

    func testHighwayExitShowsContextEarlierAndAtTheTurn() {
        var exit = ViewportFilter()
        var turn = ViewportFilter()
        let exitLead = exit.update(speed: 32, distanceToTurn: 700, time: start, kind: .exitRight)
        let turnLead = turn.update(speed: 32, distanceToTurn: 700, time: start, kind: .right)
        XCTAssertLessThan(exitLead, turnLead)
        let exitClose = exit.update(speed: 32, distanceToTurn: 0, time: start.addingTimeInterval(30),
                                    kind: .exitRight)
        let turnClose = turn.update(speed: 32, distanceToTurn: 0, time: start.addingTimeInterval(30),
                                    kind: .right)
        XCTAssertGreaterThan(exitClose, turnClose)
    }

    func testCloseFollowingTurnHoldsZoomAcrossStepChange() {
        var sequence = ViewportFilter()
        var isolated = ViewportFilter()
        for second in 0..<5 {
            let time = start.addingTimeInterval(Double(second))
            _ = sequence.update(speed: 18, distanceToTurn: Double(40 - second * 10), time: time,
                                kind: .left, followingDistance: 70)
            _ = isolated.update(speed: 18, distanceToTurn: Double(40 - second * 10), time: time,
                                kind: .left)
        }
        let time = start.addingTimeInterval(5)
        let held = sequence.update(speed: 18, distanceToTurn: 180, time: time, kind: .right)
        let released = isolated.update(speed: 18, distanceToTurn: 180, time: time, kind: .right)
        XCTAssertLessThan(held, released)
        let later = sequence.update(speed: 18, distanceToTurn: 500,
                                    time: start.addingTimeInterval(20), kind: .right)
        XCTAssertGreaterThan(later, held)
    }

    func testApproachIsMonotonicAndBounded() {
        var filter = ViewportFilter()
        var previous = 3.5
        for second in 0...100 {
            let zoom = filter.update(speed: 30, distanceToTurn: Double(1000 - second * 10),
                                     time: start.addingTimeInterval(Double(second)), kind: .sharpLeft)
            XCTAssertGreaterThanOrEqual(zoom, 0.4)
            XCTAssertLessThanOrEqual(zoom, 3.5)
            XCTAssertLessThanOrEqual(zoom, previous + 0.000001)
            previous = zoom
        }
    }

    func testInvalidInputsAndClockRollbackStayStable() {
        var filter = ViewportFilter()
        let first = filter.update(speed: 15, distanceToTurn: 500, time: start, kind: .roundabout)
        XCTAssertEqual(filter.update(speed: .nan, distanceToTurn: .nan,
                                     time: start.addingTimeInterval(-1), kind: .exitLeft,
                                     followingDistance: .infinity), first)
        let next = filter.update(speed: .nan, distanceToTurn: .infinity,
                                 time: start.addingTimeInterval(1), kind: .roundabout,
                                 followingDistance: .nan)
        XCTAssertTrue(next.isFinite)
        XCTAssertTrue((0.4...3.5).contains(next))
    }
}
