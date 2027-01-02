import CoreGraphics
import Foundation
@testable import NavGeometry
import NavManeuvers
import XCTest

final class RoadPainterTests: XCTestCase {
    private func frame(ahead: [CGPoint] = [], turn: CGPoint? = nil, vector: Bool = false) -> GeometryFrame {
        let card = DashboardCard(
            maneuver: Maneuver(kind: .straight, road: nil, instruction: "Continue"),
            progress: RideProgress(status: .tracking, stepIndex: 0, distanceToTurn: 100,
                                   remaining: 500, secondsRemaining: 50, speed: 10),
            arrival: Date(timeIntervalSince1970: 1_700_000_000)
        )
        return GeometryFrame(card: card, history: [], ahead: ahead, metersPerPixel: 1,
                             heading: 0, turn: turn, vectorAttribution: vector)
    }

    private func pixels(_ roads: [ProjectedRoad], theme: CardTheme = .dark,
                        frame: GeometryFrame? = nil) throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: 800, height: 400,
            bitsPerComponent: 8, bytesPerRow: 3200, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(gray: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 800, height: 400))
        context.translateBy(x: 0, y: 400)
        context.scaleBy(x: 1, y: -1)
        RoadPainter.draw(roads, in: context, theme: theme, frame: frame ?? self.frame())
        let image = try XCTUnwrap(context.makeImage())
        return try XCTUnwrap(image.dataProvider?.data) as Data
    }

    func testHierarchyThemesAndDeterministicLabels() throws {
        let points = [CGPoint(x: 170, y: 170), CGPoint(x: 360, y: 180), CGPoint(x: 600, y: 170)]
        let named = ProjectedRoad(points: points, name: "Cedar Avenue", kind: .major)
        let unnamed = ProjectedRoad(points: points, name: nil, kind: .major)
        let local = ProjectedRoad(points: points, name: nil, kind: .local)
        let dark = try pixels([named])
        XCTAssertEqual(dark, try pixels([named]))
        XCTAssertNotEqual(dark, try pixels([unnamed]))
        XCTAssertNotEqual(try pixels([unnamed]), try pixels([local]))
        XCTAssertNotEqual(dark, try pixels([named], theme: .daylight))
    }

    func testVectorHierarchyAndMinorLabelSuppression() throws {
        let points = [CGPoint(x: 170, y: 170), CGPoint(x: 630, y: 170)]
        let major = ProjectedRoad(points: points, name: "Cedar Avenue", kind: .major)
        let minor = ProjectedRoad(points: points, name: "Mill Path", kind: .minor)
        let unnamedMinor = ProjectedRoad(points: points, name: nil, kind: .minor)
        let vector = frame(vector: true)
        XCTAssertNotEqual(try pixels([major]), try pixels([major], frame: vector))
        XCTAssertNotEqual(try pixels([major], frame: vector),
                          try pixels([major], theme: .daylight, frame: vector))
        XCTAssertEqual(try pixels([minor], frame: vector), try pixels([unnamedMinor], frame: vector))
        XCTAssertNotEqual(try pixels([minor]), try pixels([unnamedMinor]))
    }

    func testLabelsAvoidRouteAndTurn() throws {
        let points = [CGPoint(x: 170, y: 180), CGPoint(x: 630, y: 180)]
        let named = ProjectedRoad(points: points, name: "Cedar Avenue", kind: .local)
        let unnamed = ProjectedRoad(points: points, name: nil, kind: .local)
        let protected = frame(ahead: points)
        XCTAssertEqual(try pixels([named], frame: protected), try pixels([unnamed], frame: protected))
        let short = [CGPoint(x: 350, y: 180), CGPoint(x: 450, y: 180)]
        let turn = frame(turn: CGPoint(x: 400, y: 180))
        let turnNamed = ProjectedRoad(points: short, name: "Oak", kind: .local)
        let turnUnnamed = ProjectedRoad(points: short, name: nil, kind: .local)
        XCTAssertEqual(try pixels([turnNamed], frame: turn), try pixels([turnUnnamed], frame: turn))
    }

    func testDuplicateAndOversizedNamesAreSkipped() throws {
        let first = [CGPoint(x: 170, y: 155), CGPoint(x: 340, y: 155)]
        let second = [CGPoint(x: 450, y: 190), CGPoint(x: 650, y: 190)]
        let named = ProjectedRoad(points: first, name: "Cedar", kind: .major)
        let duplicate = ProjectedRoad(points: second, name: "CEDAR", kind: .local)
        let unnamed = ProjectedRoad(points: second, name: nil, kind: .local)
        XCTAssertEqual(try pixels([named, duplicate]), try pixels([named, unnamed]))
        let oversized = ProjectedRoad(points: second, name: String(repeating: "A", count: 100_000), kind: .local)
        XCTAssertEqual(try pixels([oversized]), try pixels([unnamed]))
    }

    func testLabelWorkIsCapped() throws {
        let points = [CGPoint(x: 180, y: 160), CGPoint(x: 620, y: 160)]
        let invalid = ProjectedRoad(points: points, name: "", kind: .major)
        let named = ProjectedRoad(points: points, name: "Cedar", kind: .major)
        let unnamed = ProjectedRoad(points: points, name: nil, kind: .major)
        XCTAssertEqual(try pixels(Array(repeating: invalid, count: 100) + [named]),
                       try pixels(Array(repeating: invalid, count: 100) + [unnamed]))
    }

    func testSharpCornerAndSharedVertexRemainAligned() throws {
        let a = CGPoint(x: 200, y: 150), b = CGPoint(x: 400, y: 150)
        let c = CGPoint(x: 400, y: 210), d = CGPoint(x: 550, y: 190)
        let main = ProjectedRoad(points: [a, b, c, d], name: nil, kind: .major)
        let branch = ProjectedRoad(points: [c, CGPoint(x: 320, y: 220)], name: nil, kind: .major)
        let split = [
            ProjectedRoad(points: [a, b], name: nil, kind: .major),
            ProjectedRoad(points: [b, c], name: nil, kind: .major),
            ProjectedRoad(points: [c, d], name: nil, kind: .major),
            branch
        ]
        let whole = try pixels([main, branch])
        let pieces = try pixels(split)
        // Compare the vertex interiors, where both strokes must cover the source corner.
        for point in [b, c] {
            let offset = Int(point.y) * 3200 + Int(point.x) * 4
            XCTAssertEqual(whole.subdata(in: offset..<(offset + 4)),
                           pieces.subdata(in: offset..<(offset + 4)))
        }
    }

    func testInvalidPointsDoNotBridgeAndMapIsClipped() throws {
        let a = CGPoint(x: 10, y: 120), b = CGPoint(x: 90, y: 120)
        let c = CGPoint(x: 500, y: 200), d = CGPoint(x: 650, y: 200)
        let broken = ProjectedRoad(points: [a, b, CGPoint(x: CGFloat.nan, y: 0), c, d],
                                   name: nil, kind: .minor)
        let separate = [
            ProjectedRoad(points: [a, b], name: nil, kind: .minor),
            ProjectedRoad(points: [c, d], name: nil, kind: .minor)
        ]
        XCTAssertEqual(try pixels([broken]), try pixels(separate))
        let outside = ProjectedRoad(points: [CGPoint(x: 20, y: 30), CGPoint(x: 700, y: 30)],
                                    name: "Outside", kind: .major)
        XCTAssertEqual(try pixels([outside]), try pixels([]))
    }
}
