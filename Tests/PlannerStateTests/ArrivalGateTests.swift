import PlannerState
import XCTest

final class ArrivalGateTests: XCTestCase {
    func testReplacementSuppressesPreviousArrivalButNotNewArrival() {
        var gate = ArrivalGate()
        gate.beginChange()
        XCTAssertFalse(gate.arrival())
        XCTAssertFalse(gate.acknowledge(accepted: true))
        XCTAssertTrue(gate.arrival())
    }

    func testFailedReplacementConsumesDeferredArrivalOnce() {
        var gate = ArrivalGate()
        gate.beginChange()
        XCTAssertFalse(gate.arrival())
        XCTAssertTrue(gate.acknowledge(accepted: false))
        gate.beginChange()
        XCTAssertFalse(gate.acknowledge(accepted: false))
    }
}
