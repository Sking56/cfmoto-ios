import Foundation
import XCTest
import NavPlanning
import NavManeuvers

final class DeviationDetectorTests: XCTestCase {
    private func fix(_ time: Double, x: Double = 0, accuracy: Double = 3) throws -> RideFix {
        let coordinate = try RouteCoordinate(latitude: 0, longitude: x / 6_371_000 * 180 / .pi)
        return RideFix(coordinate: coordinate, timestamp: Date(timeIntervalSince1970: time),
                       accuracy: accuracy, speed: nil)
    }

    private func observe(_ detector: inout DeviationDetector, _ status: RideStatus,
                         _ time: Double, x: Double = 0, accuracy: Double = 3,
                         age: Double = 0) throws -> Bool {
        let sample = try fix(time, x: x, accuracy: accuracy)
        return detector.observe(status: status, fix: sample,
                                now: sample.timestamp.addingTimeInterval(age))
    }

    func testOffRouteRequiresSustainedEvidenceAndRepeatsUntilCleared() throws {
        var detector = DeviationDetector()
        XCTAssertFalse(try observe(&detector, .offRoute, 0))
        XCTAssertFalse(try observe(&detector, .offRoute, 2))
        XCTAssertTrue(try observe(&detector, .offRoute, 5))
        XCTAssertTrue(try observe(&detector, .offRoute, 6))
        XCTAssertFalse(try observe(&detector, .tracking, 7))
        XCTAssertFalse(try observe(&detector, .offRoute, 8))
    }

    func testJitterAndTemporaryDeviationDoNotConfirm() throws {
        var detector = DeviationDetector()
        for time in 0..<12 {
            let status: RideStatus = time.isMultiple(of: 2) ? .offRoute : .tracking
            XCTAssertFalse(try observe(&detector, status, Double(time)))
        }
        XCTAssertFalse(try observe(&detector, .offRoute, 12))
        XCTAssertFalse(try observe(&detector, .offRoute, 20))
        XCTAssertFalse(try observe(&detector, .arrived, 21))
    }

    func testInvalidAndDuplicateFixesCannotConfirm() throws {
        var detector = DeviationDetector()
        XCTAssertFalse(try observe(&detector, .offRoute, 0))
        XCTAssertFalse(try observe(&detector, .offRoute, 2))
        XCTAssertFalse(try observe(&detector, .offRoute, 2))
        XCTAssertFalse(try observe(&detector, .offRoute, 1))
        XCTAssertFalse(try observe(&detector, .offRoute, 4, accuracy: 26))
        XCTAssertFalse(try observe(&detector, .offRoute, 5, age: 6))
        XCTAssertFalse(try observe(&detector, .offRoute, 6, age: -1))
        XCTAssertFalse(try observe(&detector, .offRoute, 7, accuracy: .nan))
        XCTAssertFalse(try observe(&detector, .offRoute, 8))
        XCTAssertFalse(try observe(&detector, .offRoute, 10))
        XCTAssertTrue(try observe(&detector, .offRoute, 13))
    }

    func testWrongWayNeedsSustainedTravelAndSeparateEvidence() throws {
        var detector = DeviationDetector()
        XCTAssertFalse(try observe(&detector, .offRoute, 0))
        for time in [2.0, 6, 10, 12] {
            XCTAssertFalse(try observe(&detector, .wrongWay, time, x: 2))
        }
        XCTAssertTrue(try observe(&detector, .wrongWay, 14, x: 30))
        XCTAssertTrue(try observe(&detector, .wrongWay, 15, x: 31))
        XCTAssertFalse(try observe(&detector, .uncertain, 16))
        XCTAssertFalse(try observe(&detector, .wrongWay, 17, x: 40))
    }
}

extension DeviationDetectorTests {
    func testParkingLotSuppressedUntilTwoReliableTrackingFixes() throws {
        let start = try fix(0).coordinate
        var entry = RouteEntryGuard()
        func check(_ status: RideStatus, _ time: Double, _ x: Double,
                   accuracy: Double = 3) throws -> Bool {
            entry.update(status: status, fix: try fix(time, x: x, accuracy: accuracy), start: start)
        }
        XCTAssertTrue(try check(.offRoute, 1, 30))
        XCTAssertTrue(try check(.offRoute, 2, 80))
        XCTAssertFalse(try check(.tracking, 3, 90))
        XCTAssertFalse(try check(.tracking, 3, 90)) // duplicate
        XCTAssertTrue(try check(.offRoute, 4, 95))
        XCTAssertFalse(try check(.tracking, 5, 100))
        XCTAssertFalse(try check(.tracking, 6, 110, accuracy: 50))
        XCTAssertTrue(try check(.offRoute, 7, 110))
        XCTAssertFalse(try check(.tracking, 8, 115))
        XCTAssertFalse(try check(.tracking, 9, 120))
        XCTAssertFalse(try check(.offRoute, 10, 125))
    }

    func testStartOnRoadReleasesGuardForRealNearbyDeviation() throws {
        let start = try fix(0).coordinate
        var entry = RouteEntryGuard()
        XCTAssertFalse(entry.update(status: .tracking, fix: try fix(1, x: 2), start: start))
        XCTAssertFalse(entry.update(status: .tracking, fix: try fix(2, x: 8), start: start))
        XCTAssertFalse(entry.update(status: .offRoute, fix: try fix(3, x: 20), start: start))
        XCTAssertFalse(entry.update(status: .wrongWay, fix: try fix(4, x: 15), start: start))
    }

    func testClearDepartureReleasesWithoutTracking() throws {
        let start = try fix(0).coordinate
        var entry = RouteEntryGuard()
        XCTAssertTrue(entry.update(status: .offRoute, fix: try fix(1, x: 155, accuracy: 10), start: start))
        XCTAssertTrue(entry.update(status: .offRoute, fix: try fix(2, x: 200, accuracy: 40), start: start))
        XCTAssertFalse(entry.update(status: .offRoute, fix: try fix(3, x: 170, accuracy: 10), start: start))
        XCTAssertFalse(entry.update(status: .offRoute, fix: try fix(4, x: 10), start: start))
    }
}
