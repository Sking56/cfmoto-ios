import CoreGraphics
import Foundation
import NavManeuvers
import XCTest

final class ManeuverRendererTests: XCTestCase {
    private func card(kind: TurnKind = .left, status: RideStatus = .tracking,
                      distance: Double = 120, speed: Double? = 10,
                      road: String? = "Main Street", instruction: String = "Turn onto Main Street",
                      remaining: Double = 4200, arrival: Date = Date(timeIntervalSince1970: 1_700_000_000)) -> DashboardCard {
        DashboardCard(
            maneuver: Maneuver(kind: kind, road: road, instruction: instruction),
            progress: RideProgress(status: status, stepIndex: 1, distanceToTurn: distance,
                                   remaining: remaining, secondsRemaining: 600, speed: speed),
            arrival: arrival
        )
    }

    private func pixels(_ image: CGImage) throws -> Data {
        let data = try XCTUnwrap(image.dataProvider?.data)
        return data as Data
    }

    func testImageSizeAndAllTurnKinds() throws {
        let renderer = ManeuverRenderer()
        for kind in TurnKind.allCases {
            let image = try renderer.render(card(kind: kind), theme: .dark, units: .metric)
            XCTAssertEqual(image.width, 800)
            XCTAssertEqual(image.height, 400)
            XCTAssertFalse(try pixels(image).isEmpty)
        }
    }

    func testThemeUnitsAndDirectionChangeArtwork() throws {
        let renderer = ManeuverRenderer()
        let input = card(distance: 800)
        let dark = try pixels(renderer.render(input, theme: .dark, units: .metric))
        let daylight = try pixels(renderer.render(input, theme: .daylight, units: .metric))
        let imperial = try pixels(renderer.render(input, theme: .dark, units: .imperial))
        let right = try pixels(renderer.render(card(kind: .right, distance: 800), theme: .dark, units: .metric))
        XCTAssertNotEqual(dark, daylight)
        XCTAssertNotEqual(dark, imperial)
        XCTAssertNotEqual(dark, right)
    }

    func testStatusOverridesManeuver() throws {
        let renderer = ManeuverRenderer()
        let statuses: [RideStatus] = [.offRoute, .wrongWay, .uncertain, .arrived]
        for status in statuses {
            let left = try pixels(renderer.render(card(kind: .left, status: status), theme: .dark, units: .metric))
            let right = try pixels(renderer.render(card(kind: .right, status: status), theme: .dark, units: .metric))
            XCTAssertEqual(left, right)
        }
    }

    func testWarningsSuppressGuidanceAndStaleArrivalValues() throws {
        let renderer = ManeuverRenderer()
        for status in [RideStatus.offRoute, .wrongWay, .uncertain] {
            let original = card(status: status)
            let changed = card(kind: .roundabout, status: status, distance: 900,
                               speed: status == .uncertain ? nil : 10,
                               road: "Other Road", instruction: "Take the third exit",
                               remaining: 98765, arrival: Date(timeIntervalSince1970: 1_700_010_000))
            let a = try pixels(renderer.render(original, theme: .dark, units: .metric))
            let b = try pixels(renderer.render(changed, theme: .dark, units: .metric))
            XCTAssertEqual(a, b, "Warning must hide stale guidance and arrival values")
            let tracking = try pixels(renderer.render(card(), theme: .dark, units: .metric))
            XCTAssertNotEqual(a, tracking)
        }
    }

    func testUncertainDoesNotShowStaleSpeed() throws {
        let renderer = ManeuverRenderer()
        let stale = try pixels(renderer.render(card(status: .uncertain, speed: 30), theme: .daylight, units: .imperial))
        let missing = try pixels(renderer.render(card(status: .uncertain, speed: nil), theme: .daylight, units: .imperial))
        XCTAssertEqual(stale, missing)
    }

    func testTrackingShowsArrivalAndRemaining() throws {
        let renderer = ManeuverRenderer()
        let original = try pixels(renderer.render(card(), theme: .dark, units: .metric))
        let changed = try pixels(renderer.render(card(remaining: 98765, arrival: Date(timeIntervalSince1970: 1_700_010_000)),
                                                theme: .dark, units: .metric))
        XCTAssertNotEqual(original, changed)
    }

    func testLongRoundaboutInstructionRenders() throws {
        let instruction = "At the roundabout, take the third exit onto the unusually long boulevard name and continue toward the northern interchange"
        let renderer = ManeuverRenderer()
        for road in [nil, "Unusually Long Boulevard Name"] as [String?] {
            let image = try renderer.render(card(kind: .roundabout, road: road, instruction: instruction),
                                            theme: .dark, units: .metric)
            XCTAssertEqual(image.width, 800)
            XCTAssertFalse(try pixels(image).isEmpty)
        }
    }

    func testMissingAndInvalidMeasurementsRender() throws {
        let image = try ManeuverRenderer().render(
            card(kind: .unknown, distance: .nan, speed: nil, road: nil),
            theme: .daylight, units: .imperial
        )
        XCTAssertEqual(image.width, 800)
    }
}
