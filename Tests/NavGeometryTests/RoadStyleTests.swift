import CoreGraphics
import Foundation
@testable import NavGeometry
import NavManeuvers
import XCTest

final class RoadStyleTests: XCTestCase {
    private func image(_ roads: [ProjectedRoad], theme: CardTheme = .dark,
                       attribution: Bool = true, drawCredit: Bool = false) throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: 800, height: 400,
            bitsPerComponent: 8, bytesPerRow: 3200, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(gray: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 800, height: 400))
        context.translateBy(x: 0, y: 400)
        context.scaleBy(x: 1, y: -1)
        let card = DashboardCard(maneuver: Maneuver(kind: .straight, road: nil, instruction: "Continue"),
            progress: RideProgress(status: .tracking, stepIndex: 0, distanceToTurn: 100,
                                   remaining: 500, secondsRemaining: 50, speed: 10),
            arrival: Date(timeIntervalSince1970: 1_700_000_000))
        let frame = GeometryFrame(card: card, history: [], ahead: [], metersPerPixel: 1,
                                  heading: 0, turn: nil, vectorAttribution: attribution)
        RoadPainter.draw(roads, in: context, theme: theme, frame: frame)
        if drawCredit { RoadPainter.drawAttribution(in: context, theme: theme) }
        return try XCTUnwrap(context.makeImage()?.dataProvider?.data) as Data
    }

    func testNightVectorHierarchyHasIncreasingLuminance() {
        func luminance(_ rgb: (Int, Int, Int)) -> Double {
            0.299 * Double(rgb.0) + 0.587 * Double(rgb.1) + 0.114 * Double(rgb.2)
        }
        let colors = RoadPainter.darkVectorRoadColors
        XCTAssertEqual(colors.count, 3)
        XCTAssertGreaterThan(luminance(colors[1]) - luminance(colors[0]), 10)
        XCTAssertGreaterThan(luminance(colors[2]) - luminance(colors[1]), 20)
    }

    func testVectorLabelsPreferReadableOrientation() throws {
        let horizontal = [CGPoint(x: 170, y: 160), CGPoint(x: 620, y: 160)]
        let steep = [CGPoint(x: 300, y: 105), CGPoint(x: 450, y: 310)]
        for theme in [CardTheme.dark, .daylight] {
            let named = ProjectedRoad(points: horizontal, name: "Cedar Avenue", kind: .local)
            let unnamed = ProjectedRoad(points: horizontal, name: nil, kind: .local)
            XCTAssertNotEqual(try image([named], theme: theme), try image([unnamed], theme: theme))
            let steepNamed = ProjectedRoad(points: steep, name: "Cedar Avenue", kind: .local)
            let steepUnnamed = ProjectedRoad(points: steep, name: nil, kind: .local)
            XCTAssertEqual(try image([steepNamed], theme: theme), try image([steepUnnamed], theme: theme))
        }
    }

    func testAttributionSpaceIsReservedForVectorLabels() throws {
        let points = [CGPoint(x: 485, y: 330), CGPoint(x: 775, y: 330)]
        let named = ProjectedRoad(points: points, name: "Cedar", kind: .major)
        let unnamed = ProjectedRoad(points: points, name: nil, kind: .major)
        for theme in [CardTheme.dark, .daylight] {
            XCTAssertEqual(try image([named], theme: theme, drawCredit: true),
                           try image([unnamed], theme: theme, drawCredit: true))
            XCTAssertNotEqual(try image([], theme: theme),
                              try image([], theme: theme, drawCredit: true))
        }
    }
}
