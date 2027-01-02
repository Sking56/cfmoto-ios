import NavPlanning
import PlannerState
import XCTest

@available(macOS 14, *)
final class TripPlanTests: XCTestCase {
    private func stop(_ number: Int, name: String? = nil) throws -> Destination {
        try Destination(name: name ?? "Stop \(number)", subtitle: nil,
                        coordinate: RouteCoordinate(latitude: Double(number), longitude: 0))
    }

    @MainActor func testCapacityAndCoordinateDuplicates() throws {
        let plan = TripPlan()
        let a = try stop(1)
        let b = try stop(2)
        XCTAssertTrue(plan.append(a))
        XCTAssertFalse(plan.append(try stop(1, name: "Another label")))
        XCTAssertNotNil(plan.issue)
        XCTAssertTrue(plan.append(b))
        XCTAssertTrue(plan.append(a)) // Return trips are valid.
        for number in 3...7 { XCTAssertTrue(plan.append(try stop(number))) }
        XCTAssertEqual(plan.stops.count, 8)
        XCTAssertFalse(plan.append(try stop(8)))
        XCTAssertFalse(plan.active)
    }

    @MainActor func testMoveUsesFinalIndexAndRejectsAdjacentDuplicates() throws {
        let plan = TripPlan()
        let a = try stop(1), b = try stop(2), c = try stop(3), d = try stop(4)
        for item in [a, b, c, d] { plan.append(item) }
        XCTAssertTrue(plan.move(0, 2))
        XCTAssertEqual(plan.stops, [b, c, a, d])
        XCTAssertTrue(plan.move(3, 0))
        XCTAssertEqual(plan.stops, [d, b, c, a])
        XCTAssertFalse(plan.move(-1, 0))
        XCTAssertFalse(plan.remove(4))

        plan.clear()
        for item in [a, b, a] { plan.append(item) }
        XCTAssertFalse(plan.remove(1)) // Would leave adjacent copies of A.
        XCTAssertFalse(plan.move(1, 2))
        XCTAssertEqual(plan.stops, [a, b, a])
    }

    @MainActor func testActiveFirstIsProtectedAndAdvanceReturnsNext() throws {
        let plan = TripPlan()
        let a = try stop(1), b = try stop(2), c = try stop(3)
        for item in [a, b, c] { plan.append(item) }
        plan.begin(try stop(1, name: "Same coordinate"))
        XCTAssertTrue(plan.active)
        XCTAssertEqual(plan.stops, [a, b, c])
        XCTAssertFalse(plan.remove(0))
        XCTAssertFalse(plan.move(0, 1))
        XCTAssertFalse(plan.move(1, 0))
        XCTAssertTrue(plan.move(2, 1))
        XCTAssertEqual(plan.advance(), c)
        XCTAssertTrue(plan.active)
        XCTAssertEqual(plan.advance(), b)
        XCTAssertTrue(plan.active)
        XCTAssertNil(plan.advance())
        XCTAssertFalse(plan.active)
        XCTAssertTrue(plan.stops.isEmpty)
        XCTAssertNil(plan.advance())
    }

    @MainActor func testBeginReplacementClearAndEnd() throws {
        let plan = TripPlan()
        let a = try stop(1), b = try stop(2), c = try stop(3)
        plan.append(a)
        plan.append(b)
        XCTAssertNil(plan.advance()) // Inactive queues cannot be consumed.
        plan.begin(c)
        XCTAssertEqual(plan.stops, [c])
        plan.append(a)
        plan.clear()
        XCTAssertEqual(plan.stops, [c])
        XCTAssertTrue(plan.active)
        plan.issue = "Route unavailable"
        plan.end()
        XCTAssertFalse(plan.active)
        XCTAssertTrue(plan.stops.isEmpty)
        XCTAssertNil(plan.issue)
    }
}
