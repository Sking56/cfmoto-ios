import Foundation
import NavPlanning
import NavManeuvers
@testable import NavProjection
import XCTest

final class DashboardCadenceTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    private func fix(longitude: Double = 0, seconds: Double = 0, speed: Double = 0) throws -> RideFix {
        RideFix(coordinate: try RouteCoordinate(latitude: 0, longitude: longitude),
                timestamp: start.addingTimeInterval(seconds), accuracy: 3, speed: speed)
    }

    func testStationaryRepeatedFixAndExpiry() throws {
        var cadence = DashboardCadence()
        let stationary = try fix()
        XCTAssertTrue(cadence.shouldSample(at: start, fix: stationary, course: nil))
        cadence.sampled(at: start, fix: stationary, course: nil)
        XCTAssertFalse(cadence.shouldSample(at: start.addingTimeInterval(0.1), fix: stationary, course: nil))
        XCTAssertTrue(cadence.shouldSample(at: start.addingTimeInterval(0.51), fix: stationary, course: nil))
        cadence.sampled(at: start.addingTimeInterval(9.9), fix: stationary, course: nil)
        XCTAssertTrue(cadence.shouldSample(at: start.addingTimeInterval(10.01), fix: stationary, course: nil))
        cadence.sampled(at: start.addingTimeInterval(11), fix: stationary, course: nil)
        let recovered = try fix(seconds: 11)
        XCTAssertTrue(cadence.shouldSample(at: start.addingTimeInterval(11), fix: recovered, course: nil))
    }

    func testMotionHeadingAndStops() throws {
        var cadence = DashboardCadence()
        let moving = try fix(speed: 10)
        cadence.sampled(at: start, fix: moving, course: 90)
        XCTAssertFalse(cadence.shouldSample(at: start.addingTimeInterval(0.1), fix: moving, course: 90))
        XCTAssertTrue(cadence.shouldSample(at: start.addingTimeInterval(0.21), fix: moving, course: 90))
        let displaced = try fix(longitude: 0.0001, seconds: 0.1, speed: 10)
        XCTAssertFalse(cadence.shouldSample(at: start.addingTimeInterval(0.1), fix: displaced, course: 90))
        XCTAssertTrue(cadence.shouldSample(at: start.addingTimeInterval(0.21), fix: displaced, course: 90))
        XCTAssertTrue(cadence.shouldSample(at: start.addingTimeInterval(0.1), fix: moving, course: 91))
        let stopped = try fix(seconds: 0.1)
        XCTAssertTrue(cadence.shouldSample(at: start.addingTimeInterval(0.1), fix: stopped, course: 90))
    }

    func testNewFixAfterNoLocationAndClockReversal() throws {
        var cadence = DashboardCadence()
        cadence.sampled(at: start, fix: nil, course: nil)
        XCTAssertTrue(cadence.shouldSample(at: start.addingTimeInterval(0.1), fix: try fix(seconds: 0.1), course: nil))
        XCTAssertTrue(cadence.shouldSample(at: start.addingTimeInterval(-1), fix: nil, course: nil))
    }
}
