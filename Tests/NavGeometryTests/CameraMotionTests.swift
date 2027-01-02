import Foundation
@testable import NavGeometry
import XCTest

final class CameraMotionTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    func testInterpolatesTowardLatestMatchWithoutExtrapolation() {
        var motion = CameraMotion()
        XCTAssertEqual(motion.update(position: 100, speed: 10, fixTime: start, now: start), 100)
        let fix = start.addingTimeInterval(1)
        XCTAssertEqual(motion.update(position: 110, speed: 10, fixTime: fix, now: fix), 100)
        let middle = motion.update(position: 110, speed: 10, fixTime: fix, now: fix.addingTimeInterval(0.35))
        XCTAssertEqual(middle, 105, accuracy: 0.001)
        XCTAssertEqual(motion.update(position: 110, speed: 10, fixTime: fix,
                                     now: fix.addingTimeInterval(1)), 110)
        XCTAssertEqual(motion.update(position: 110, speed: 10, fixTime: fix,
                                     now: fix.addingTimeInterval(2)), 110)
    }

    func testNewFixContinuesFromDisplayedPosition() {
        var motion = CameraMotion()
        _ = motion.update(position: 0, speed: 10, fixTime: start, now: start)
        let second = start.addingTimeInterval(1)
        _ = motion.update(position: 10, speed: 10, fixTime: second, now: second)
        let third = start.addingTimeInterval(1.4)
        let value = motion.update(position: 14, speed: 10, fixTime: third, now: third)
        XCTAssertGreaterThan(value, 0)
        XCTAssertLessThan(value, 10)
        let later = motion.update(position: 14, speed: 10, fixTime: third, now: third.addingTimeInterval(0.2))
        XCTAssertGreaterThan(later, value)
        XCTAssertLessThanOrEqual(later, 14)
    }

    func testStationaryNoiseAndBackwardCorrection() {
        var motion = CameraMotion()
        _ = motion.update(position: 100, speed: 0, fixTime: start, now: start)
        let second = start.addingTimeInterval(1)
        XCTAssertEqual(motion.update(position: 102, speed: 0, fixTime: second, now: second), 100)
        XCTAssertEqual(motion.update(position: 102, speed: 0, fixTime: second,
                                     now: second.addingTimeInterval(1)), 100)
        let third = start.addingTimeInterval(2)
        XCTAssertEqual(motion.update(position: 99, speed: 0, fixTime: third, now: third), 99)
    }

    func testJumpsGapsClockChangesAndResetSnap() {
        var motion = CameraMotion()
        _ = motion.update(position: 0, speed: 10, fixTime: start, now: start)
        let next = start.addingTimeInterval(1)
        XCTAssertEqual(motion.update(position: 100, speed: 10, fixTime: next, now: next), 100)
        let gap = start.addingTimeInterval(10)
        XCTAssertEqual(motion.update(position: 110, speed: 10, fixTime: gap, now: gap), 110)
        XCTAssertEqual(motion.update(position: 108, speed: 10, fixTime: next, now: next), 108)
        motion.reset()
        XCTAssertEqual(motion.update(position: 50, speed: 10, fixTime: gap, now: gap), 50)
        XCTAssertEqual(motion.update(position: .nan, speed: nil, fixTime: gap, now: gap), 0)
        XCTAssertEqual(motion.update(position: 60, speed: nil, fixTime: gap, now: gap), 60)
    }

    func testStaleOrFutureFixDoesNotInterpolate() {
        var motion = CameraMotion()
        _ = motion.update(position: 10, speed: 5, fixTime: start, now: start)
        XCTAssertEqual(motion.update(position: 20, speed: 5, fixTime: start.addingTimeInterval(1),
                                     now: start.addingTimeInterval(5)), 20)
        XCTAssertEqual(motion.update(position: 30, speed: 5, fixTime: start.addingTimeInterval(7),
                                     now: start.addingTimeInterval(6)), 30)
    }
}
