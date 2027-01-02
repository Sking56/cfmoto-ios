import CoreGraphics
import Foundation
import NavGeometry
import NavManeuvers
import XCTest

final class GuidanceBannerTests: XCTestCase {
    private func frame(status: RideStatus = .tracking, road: String = "Cedar Avenue",
                       following: TurnKind? = nil, gap: Double? = nil, current: TurnKind = .left,
                       distance: Double = 120, speed: Double = 10) -> GeometryFrame {
        let card = DashboardCard(
            maneuver: Maneuver(kind: current, road: road, instruction: "Turn left"),
            progress: RideProgress(status: status, stepIndex: 0, distanceToTurn: distance,
                                   remaining: 4000, secondsRemaining: 400, speed: speed),
            arrival: Date(timeIntervalSince1970: 1_700_000_000)
        )
        return GeometryFrame(card: card, history: [], ahead: [], metersPerPixel: 1,
                             heading: 0, turn: nil,
                             followingManeuver: following.map { Maneuver(kind: $0, road: nil, instruction: "Next") },
                             followingDistance: gap)
    }

    private func pixels(_ frame: GeometryFrame, notice: RerouteNotice = .none,
                        theme: CardTheme = .dark) throws -> Data {
        let image = try GeometryRenderer().render(frame, theme: theme, units: .metric, notice: notice)
        XCTAssertEqual(image.width, 800)
        XCTAssertEqual(image.height, 400)
        return try XCTUnwrap(image.dataProvider?.data) as Data
    }

    func testCloseFollowingTurnAppearsOnlyForTracking() throws {
        for theme in [CardTheme.dark, .daylight] {
            let base = try pixels(frame(), theme: theme)
            let close = frame(following: .right, gap: 80)
            XCTAssertNotEqual(base, try pixels(close, theme: theme))
            XCTAssertEqual(base, try pixels(frame(following: .right, gap: 500), theme: theme))
            XCTAssertEqual(base, try pixels(frame(following: .straight, gap: 40), theme: theme))
            XCTAssertEqual(base, try pixels(frame(following: .right, gap: .nan), theme: theme))
            for notice in [RerouteNotice.calculating, .unavailable, .restored] {
                XCTAssertEqual(try pixels(frame(), notice: notice, theme: theme),
                               try pixels(close, notice: notice, theme: theme))
            }
            for status in [RideStatus.offRoute, .wrongWay, .uncertain, .arrived] {
                XCTAssertEqual(try pixels(frame(status: status), theme: theme),
                               try pixels(frame(status: status, following: .right, gap: 80), theme: theme))
            }
        }
    }

    func testFollowingTurnWaitsForCurrentActionableTurn() throws {
        let distant = try pixels(frame(distance: 1000))
        XCTAssertEqual(distant, try pixels(frame(following: .right, gap: 80, distance: 1000)))
        let slow = try pixels(frame(distance: 300))
        XCTAssertEqual(slow, try pixels(frame(following: .right, gap: 80, distance: 300)))
        let fast = try pixels(frame(distance: 300, speed: 30))
        XCTAssertNotEqual(fast, try pixels(frame(following: .right, gap: 80, distance: 300, speed: 30)))
        for kind in [TurnKind.straight, .unknown, .arrive] {
            XCTAssertEqual(try pixels(frame(current: kind)),
                           try pixels(frame(following: .right, gap: 80, current: kind)))
        }
        let capped = try pixels(frame(distance: 600, speed: 100))
        XCTAssertEqual(capped, try pixels(frame(following: .right, gap: 80, distance: 600, speed: 100)))
    }

    func testLongStreetNamesStayWithinBanner() throws {
        let prefix = String(repeating: "Cedar Avenue ", count: 20)
        let first = try pixels(frame(road: prefix + "North", following: .right, gap: 80))
        let second = try pixels(frame(road: prefix + "South", following: .right, gap: 80))
        XCTAssertEqual(first, second, "Text beyond the truncation point should not alter the artwork")
        XCTAssertNotEqual(first, try pixels(frame(road: "Oak Road", following: .right, gap: 80)))
    }
}
