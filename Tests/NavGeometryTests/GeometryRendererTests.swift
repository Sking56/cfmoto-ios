import CoreGraphics
import Foundation
import NavGeometry
import NavManeuvers
import XCTest

final class GeometryRendererTests: XCTestCase {
    private func frame(kind: TurnKind = .left, status: RideStatus = .tracking,
                       history: [CGPoint] = [CGPoint(x: 400, y: 340), CGPoint(x: 400, y: 259)],
                       ahead: [CGPoint] = [CGPoint(x: 400, y: 259), CGPoint(x: 400, y: 160),
                                           CGPoint(x: 260, y: 120)],
                       turn: CGPoint? = CGPoint(x: 400, y: 160),
                       heading: Double = 0) -> GeometryFrame {
        let card = DashboardCard(
            maneuver: Maneuver(kind: kind, road: "Cedar Avenue", instruction: "Turn onto Cedar Avenue"),
            progress: RideProgress(status: status, stepIndex: 1, distanceToTurn: 120,
                                   remaining: 4200, secondsRemaining: 420, speed: 12),
            arrival: Date(timeIntervalSince1970: 1_700_000_000)
        )
        return GeometryFrame(card: card, history: history, ahead: ahead, metersPerPixel: 1.2,
                             heading: heading, turn: turn)
    }

    private func pixels(_ image: CGImage) throws -> Data {
        try XCTUnwrap(image.dataProvider?.data) as Data
    }

    func testAllManeuversAndThemesRenderAtDashboardSize() throws {
        let renderer = GeometryRenderer()
        for kind in TurnKind.allCases {
            for theme in [CardTheme.dark, .daylight] {
                let image = try renderer.render(frame(kind: kind), theme: theme, units: .metric)
                XCTAssertEqual(image.width, 800)
                XCTAssertEqual(image.height, 400)
                XCTAssertFalse(try pixels(image).isEmpty)
            }
        }
    }

    func testThemeUnitsAndRouteLayersAffectImage() throws {
        let renderer = GeometryRenderer()
        let base = try pixels(renderer.render(frame(), theme: .dark, units: .metric))
        XCTAssertNotEqual(base, try pixels(renderer.render(frame(), theme: .daylight, units: .metric)))
        XCTAssertNotEqual(base, try pixels(renderer.render(frame(), theme: .dark, units: .imperial)))
        XCTAssertNotEqual(base, try pixels(renderer.render(frame(kind: .right), theme: .dark, units: .metric)))
        XCTAssertNotEqual(base, try pixels(renderer.render(frame(history: []), theme: .dark, units: .metric)))
        XCTAssertNotEqual(base, try pixels(renderer.render(frame(ahead: [], turn: nil), theme: .dark, units: .metric)))
        XCTAssertNotEqual(base, try pixels(renderer.render(frame(heading: 45), theme: .dark, units: .metric)))
    }

    private func pixel(_ image: CGImage, x: Int, y: Int) throws -> Data {
        let data = try pixels(image)
        XCTAssertEqual(image.bitsPerPixel, 32)
        let offset = y * image.bytesPerRow + x * 4
        return data.subdata(in: offset..<(offset + 4))
    }

    func testCompassNorthRotatesAgainstHeading() throws {
        let renderer = GeometryRenderer()
        let north = try renderer.render(frame(heading: 0), theme: .dark, units: .metric)
        let east = try renderer.render(frame(heading: 90), theme: .dark, units: .metric)
        let mint = try pixel(north, x: 100, y: 83)
        XCTAssertEqual(try pixel(north, x: 764, y: 107), mint)
        XCTAssertEqual(try pixel(east, x: 761, y: 109), mint)
        XCTAssertNotEqual(try pixel(east, x: 764, y: 103), mint)
        XCTAssertNotEqual(try pixel(north, x: 758, y: 109), mint)
    }

    func testRoundaboutAndDirectionalSymbolsDiffer() throws {
        let renderer = GeometryRenderer()
        let left = try pixels(renderer.render(frame(kind: .exitLeft), theme: .dark, units: .metric))
        let right = try pixels(renderer.render(frame(kind: .exitRight), theme: .dark, units: .metric))
        let circle = try pixels(renderer.render(frame(kind: .roundabout), theme: .dark, units: .metric))
        XCTAssertNotEqual(circle, left)
        XCTAssertNotEqual(circle, right)
        XCTAssertNotEqual(left, right)
    }

    func testNonTrackingUsesManeuverRenderer() throws {
        for status in [RideStatus.offRoute, .wrongWay, .uncertain, .arrived] {
            let input = frame(status: status)
            let actual = try pixels(GeometryRenderer().render(input, theme: .dark, units: .imperial))
            let expected = try pixels(ManeuverRenderer().render(input.card, theme: .dark, units: .imperial))
            XCTAssertEqual(actual, expected)
        }
    }

    func testInvalidGeometryIsIgnored() throws {
        let invalid = CGPoint(x: CGFloat.nan, y: CGFloat.infinity)
        let input = frame(history: [invalid], ahead: [invalid, CGPoint(x: 400, y: 200), invalid],
                          turn: invalid, heading: .nan)
        let image = try GeometryRenderer().render(input, theme: .daylight, units: .metric)
        XCTAssertEqual(image.width, 800)
        XCTAssertFalse(try pixels(image).isEmpty)
    }
}
