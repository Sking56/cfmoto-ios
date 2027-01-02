import Foundation
import Network
import NavProjection
import XCTest

final class DashboardRecoveryTests: XCTestCase {
    private let service = NWEndpoint.service(name: "A", type: "_easyconn._tcp", domain: "local.", interface: nil)
    private let now = Date(timeIntervalSince1970: 120)

    func testSingleRetryAndOriginalDeadline() {
        let end = now.addingTimeInterval(1)
        for expiry in [now, end] {
            var policy = DashboardRecovery(service: service, deadline: end, enabled: true)
            XCTAssertFalse(policy.accept(service, foreground: true, now: now))
            XCTAssertTrue(policy.request(.receiverClosed, sent: 3, foreground: true, now: now))
            XCTAssertEqual(policy.accept(service, foreground: true, now: expiry), expiry < end)
            XCTAssertFalse(policy.accept(service, foreground: true, now: now))
            XCTAssertFalse(policy.request(.transportFailure, sent: 3, foreground: true, now: now))
        }
    }

    func testRetryRequiresOriginalDashboardAndForeground() {
        let other = NWEndpoint.service(name: "B", type: "_easyconn._tcp", domain: "local.", interface: nil)
        for (endpoint, foreground) in [(other, true), (service, false)] {
            var policy = DashboardRecovery(service: service, deadline: .distantFuture, enabled: true)
            XCTAssertTrue(policy.request(.transportFailure, sent: 1, foreground: true, now: now))
            XCTAssertFalse(policy.accept(endpoint, foreground: foreground, now: now))
            XCTAssertFalse(policy.accept(service, foreground: true, now: now))
        }
    }

    func testNoRecoveryBeforeStreamingOrAfterStop() {
        var policy = DashboardRecovery(service: service, deadline: .distantFuture, enabled: true)
        for reason in [RideEnd.stopped, .timeLimit, .locationDenied, .locationFailure, .renderFailure] {
            XCTAssertFalse(policy.request(reason, sent: 4, foreground: true, now: now))
        }
        XCTAssertFalse(policy.request(.receiverClosed, sent: 0, foreground: true, now: now))
        XCTAssertFalse(policy.request(.receiverClosed, sent: 4, foreground: false, now: now))
        var disabled = DashboardRecovery(service: service, deadline: .distantFuture, enabled: false)
        XCTAssertFalse(disabled.request(.receiverClosed, sent: 4, foreground: true, now: now))
    }
}
