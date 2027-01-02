import NavGeometry
import XCTest

final class MapRecoveryTests: XCTestCase {
    func testBackoffCapsAndSuccessResets() {
        var recovery = MapRecovery()
        let delays = (0..<9).map { _ in recovery.failed() }
        XCTAssertEqual(delays, [2, 4, 8, 16, 32, 60, 60, 60, 60])
        recovery.succeeded()
        XCTAssertEqual(recovery.failed(), 2)
    }

    func testConnectivityRetriesOnlyPendingFailureOnRestoration() {
        var recovery = MapRecovery()
        XCTAssertFalse(recovery.connectivityChanged(available: true))
        XCTAssertFalse(recovery.connectivityChanged(available: false))
        XCTAssertFalse(recovery.connectivityChanged(available: true))

        XCTAssertEqual(recovery.failed(), 2)
        XCTAssertFalse(recovery.connectivityChanged(available: true))
        XCTAssertFalse(recovery.connectivityChanged(available: false))
        XCTAssertFalse(recovery.connectivityChanged(available: false))
        XCTAssertTrue(recovery.connectivityChanged(available: true))
        XCTAssertFalse(recovery.connectivityChanged(available: true))

        // Restoration requests a retry; only success clears the failure.
        XCTAssertFalse(recovery.connectivityChanged(available: false))
        XCTAssertTrue(recovery.connectivityChanged(available: true))
        recovery.succeeded()
        XCTAssertFalse(recovery.connectivityChanged(available: false))
        XCTAssertFalse(recovery.connectivityChanged(available: true))
        XCTAssertEqual(recovery.failed(), 2)
    }

    func testInitialOnlineObservationIsNotARestoration() {
        var recovery = MapRecovery()
        _ = recovery.failed()
        XCTAssertFalse(recovery.connectivityChanged(available: true))
        XCTAssertFalse(recovery.connectivityChanged(available: true))
        XCTAssertFalse(recovery.connectivityChanged(available: false))
        XCTAssertTrue(recovery.connectivityChanged(available: true))
    }
}
