import Foundation
@testable import NavGeometry
import XCTest

final class RollingMapBudgetTests: XCTestCase {
    private let mib = 1024 * 1024

    func testConfiguredCapacities() {
        for size in [12, 36, 72] {
            var budget = RollingMapBudget(mebibytes: size)
            XCTAssertTrue(budget.reserve(bytes: size * mib, at: 0))
            XCTAssertFalse(budget.reserve(bytes: 1, at: 0))
            XCTAssertEqual(budget.delay(for: size * mib + 1, at: 0), .infinity)
        }
        var disabled = RollingMapBudget(mebibytes: -1)
        XCTAssertFalse(disabled.reserve(bytes: 1, at: 0))
    }

    func testBucketsNeverExpireBeforeFullInterval() {
        // A 60-second interval uses one-second buckets.
        var budget = RollingMapBudget(mebibytes: 1, interval: 60)
        XCTAssertTrue(budget.reserve(bytes: mib / 2, at: 0.99))
        XCTAssertTrue(budget.reserve(bytes: mib / 2, at: 1.01))
        XCTAssertFalse(budget.reserve(bytes: 1, at: 60.99))
        XCTAssertEqual(budget.delay(for: mib / 2, at: 60.99), 0.01, accuracy: 0.0001)
        XCTAssertTrue(budget.reserve(bytes: mib / 2, at: 61))
        XCTAssertFalse(budget.reserve(bytes: 1, at: 61))
        XCTAssertEqual(budget.delay(for: mib, at: 61), 61, accuracy: 0.0001)
        XCTAssertTrue(budget.reserve(bytes: mib / 2, at: 62))
    }

    func testRefundOnlyMostRecentReservation() {
        var budget = RollingMapBudget(mebibytes: 1, interval: 60)
        XCTAssertTrue(budget.reserve(bytes: 600_000, at: 0))
        XCTAssertTrue(budget.reserve(bytes: 400_000, at: 0))
        budget.refund(bytes: 500_000)
        // The earlier reservation is still charged.
        XCTAssertTrue(budget.reserve(bytes: mib - 600_000, at: 0))
        budget.refund(bytes: 10)
        budget.refund(bytes: 20)
        XCTAssertTrue(budget.reserve(bytes: 30, at: 0))
        XCTAssertFalse(budget.reserve(bytes: 1, at: 0))
    }

    func testFailedReservationDoesNotPermitRefundOfEarlierBytes() {
        var budget = RollingMapBudget(mebibytes: 1)
        XCTAssertTrue(budget.reserve(bytes: mib, at: 0))
        XCTAssertFalse(budget.reserve(bytes: 1, at: 0))
        // A failed reserve does not create a refundable charge.
        budget.refund(bytes: 1)
        XCTAssertFalse(budget.reserve(bytes: 1, at: 0))
        XCTAssertFalse(budget.reserve(bytes: 1, at: 0))
    }

    func testRollbackDoesNotExpireOrRewindBuckets() {
        var budget = RollingMapBudget(mebibytes: 1, interval: 60)
        XCTAssertTrue(budget.reserve(bytes: mib, at: 100))
        XCTAssertFalse(budget.reserve(bytes: 1, at: 20))
        XCTAssertEqual(budget.delay(for: 1, at: 20), 141, accuracy: 0.0001)
        XCTAssertFalse(budget.reserve(bytes: 1, at: 160.99))
        XCTAssertTrue(budget.reserve(bytes: mib, at: 161))
        XCTAssertFalse(budget.reserve(bytes: 1, at: 100))
    }

    func testInvalidInputsCannotFreeBudget() {
        var budget = RollingMapBudget(mebibytes: 1)
        XCTAssertTrue(budget.reserve(bytes: mib, at: 0))
        for time in [Double.nan, .infinity, -.infinity, -1] {
            XCTAssertFalse(budget.reserve(bytes: 1, at: time))
            XCTAssertEqual(budget.delay(for: 1, at: time), .infinity)
        }
        XCTAssertFalse(budget.reserve(bytes: -1, at: 0))
        XCTAssertEqual(budget.delay(for: -1, at: 0), .infinity)
        budget.refund(bytes: -1)
        XCTAssertFalse(budget.reserve(bytes: 1, at: 0))
    }

    func testTinyReservationsHaveBoundedStorage() {
        var budget = RollingMapBudget(mebibytes: 1, interval: 60)
        for tick in 0..<180 {
            for _ in 0..<1_000 {
                XCTAssertTrue(budget.reserve(bytes: 1, at: Double(tick) + 0.5))
            }
            XCTAssertLessThanOrEqual(budget.bucketCount, 62)
        }
        XCTAssertLessThanOrEqual(budget.bucketCount, 62)
    }
}
