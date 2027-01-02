import CoreGraphics
import Foundation
import NavGeometry
import NavManeuvers
import XCTest

final class RerouteNoticeTests: XCTestCase {
    private func frame(_ status: RideStatus) -> GeometryFrame {
        let card = DashboardCard(
            maneuver: Maneuver(kind: .left, road: "Cedar Avenue", instruction: "Turn left"),
            progress: RideProgress(status: status, stepIndex: 1, distanceToTurn: 120,
                                   remaining: 4200, secondsRemaining: 420, speed: 12),
            arrival: Date(timeIntervalSince1970: 1_700_000_000)
        )
        return GeometryFrame(card: card, history: [], ahead: [], metersPerPixel: 1.2,
                             heading: 0, turn: nil)
    }

    private func pixels(_ image: CGImage) throws -> Data {
        try XCTUnwrap(image.dataProvider?.data) as Data
    }

    func testNoticesAppearAcrossNavigationStatusesAndThemes() throws {
        let renderer = GeometryRenderer()
        for status in [RideStatus.tracking, .offRoute, .wrongWay, .uncertain, .arrived] {
            for theme in [CardTheme.dark, .daylight] {
                let input = frame(status)
                let base = try pixels(renderer.render(input, theme: theme, units: .metric))
                XCTAssertEqual(base, try pixels(renderer.render(input, theme: theme, units: .metric, notice: .none)))
                let notices: [RerouteNotice] = [.calculating, .unavailable, .restored]
                let images = try notices.map {
                    try pixels(renderer.render(input, theme: theme, units: .metric, notice: $0))
                }
                if status == .uncertain || status == .arrived {
                    for image in images { XCTAssertEqual(base, image) }
                    continue
                }
                for image in images { XCTAssertNotEqual(base, image) }
                XCTAssertNotEqual(images[0], images[1])
                XCTAssertNotEqual(images[1], images[2])
                XCTAssertNotEqual(images[0], images[2])
            }
        }
    }
}
