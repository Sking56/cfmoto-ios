import XCTest
import NavGeometry

final class HeadingFilterTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    func testNorthCrossingUsesShortestArc() {
        var filter = HeadingFilter()
        XCTAssertEqual(filter.update(course: 350, speed: 5, routeBearing: 90, time: start), 350)
        let next = filter.update(course: 10, speed: 5, routeBearing: 90, time: start.addingTimeInterval(1))
        XCTAssertTrue(next > 0 && next < 10)

        var reverse = HeadingFilter()
        _ = reverse.update(course: 10, speed: 5, routeBearing: 90, time: start)
        let back = reverse.update(course: 350, speed: 5, routeBearing: 90, time: start.addingTimeInterval(1))
        XCTAssertTrue(back > 350 && back < 360)
    }

    func testStationaryCourseNoiseAndSpeedHysteresis() {
        var filter = HeadingFilter()
        XCTAssertEqual(filter.update(course: 220, speed: 0.2, routeBearing: 45, time: start), 45)
        XCTAssertEqual(filter.update(course: 300, speed: 1.2, routeBearing: 180, time: start.addingTimeInterval(1)), 45)
        let moving = filter.update(course: 90, speed: 2, routeBearing: 0, time: start.addingTimeInterval(2))
        let slowing = filter.update(course: 100, speed: 1, routeBearing: 0, time: start.addingTimeInterval(3))
        XCTAssertGreaterThan(slowing, moving)
        XCTAssertEqual(filter.update(course: 270, speed: 0.5, routeBearing: 270, time: start.addingTimeInterval(4)), slowing)
    }

    func testRouteFallbackAndCoursePriority() {
        var filter = HeadingFilter()
        _ = filter.update(course: 0, speed: 3, routeBearing: 0, time: start)
        let fallback = filter.update(course: -1, speed: 3, routeBearing: 90, time: start.addingTimeInterval(1))
        XCTAssertGreaterThan(fallback, 0)
        XCTAssertLessThan(fallback, 90)
        let gps = filter.update(course: 0, speed: 3, routeBearing: 90, time: start.addingTimeInterval(2))
        XCTAssertLessThan(gps, fallback)
    }

    func testStaleTimesAndLargeChanges() {
        var filter = HeadingFilter()
        _ = filter.update(course: 0, speed: 5, routeBearing: 0, time: start)
        let next = filter.update(course: 180, speed: 5, routeBearing: 0, time: start.addingTimeInterval(0.1))
        XCTAssertGreaterThan(next, 0)
        XCTAssertLessThanOrEqual(next, 9.000001)
        XCTAssertEqual(filter.update(course: 270, speed: 0, routeBearing: 270, time: start), next)
        XCTAssertEqual(filter.update(course: 270, speed: 0, routeBearing: 270, time: start.addingTimeInterval(0.1)), next)
        let later = filter.update(course: 180, speed: 5, routeBearing: 0, time: start.addingTimeInterval(100))
        XCTAssertLessThanOrEqual(later - next, 180.000001)
    }

    func testInvalidInputsRemainFinite() {
        var filter = HeadingFilter()
        XCTAssertEqual(filter.update(course: .nan, speed: .infinity, routeBearing: .nan, time: start), 0)
        let heading = filter.update(course: .infinity, speed: 3, routeBearing: -10, time: start.addingTimeInterval(1))
        XCTAssertGreaterThan(heading, 350)
        XCTAssertLessThan(heading, 360)
    }
}
