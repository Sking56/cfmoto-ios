import CoreGraphics
import Foundation
import NavGeometry
import NavManeuvers
import NavPlanning
@testable import NavProjection
import XCTest

final class FrameReuseTests: XCTestCase {
    private func frame(status: RideStatus = .tracking, heading: Double = 0, scale: Double = 1,
                       arrival: Date = Date(timeIntervalSince1970: 1_700_000_000),
                       roads: [ProjectedRoad] = [], ahead: [CGPoint] = [.init(x: 400, y: 100)],
                       approaching: Bool = false, areas: [ProjectedArea] = [], attributed: Bool = false) -> GeometryFrame {
        let card = DashboardCard(maneuver: Maneuver(kind: .left, road: "Main", instruction: "Turn left"),
                                 progress: RideProgress(status: status, stepIndex: 0, distanceToTurn: 100,
                                                        remaining: 1000, secondsRemaining: 100, speed: 0),
                                 arrival: arrival)
        return GeometryFrame(card: card, history: [], ahead: ahead, metersPerPixel: scale,
                             heading: heading, turn: nil, approachingStart: approaching, roads: roads, areas: areas, vectorAttribution: attributed)
    }

    private func key(_ frame: GeometryFrame, _ notice: RerouteNotice = .none) -> DashboardFrameKey {
        DashboardFrameKey(frame: frame, notice: notice)
    }

    func testIdenticalFramesReuseAndVisualChangesInvalidate() {
        let base = key(frame())
        XCTAssertEqual(base, key(frame()))
        XCTAssertEqual(base, key(frame(arrival: Date(timeIntervalSince1970: 1_700_000_001))))
        XCTAssertNotEqual(base, key(frame(heading: 0.1)))
        XCTAssertNotEqual(base, key(frame(scale: 1.01)))
        XCTAssertNotEqual(base, key(frame(ahead: [.init(x: 401, y: 100)])))
        XCTAssertNotEqual(base, key(frame(approaching: true)))
        XCTAssertNotEqual(base, key(frame(), .calculating))
        XCTAssertNotEqual(key(frame(), .calculating), key(frame(), .restored))
        XCTAssertNotEqual(base, key(frame(arrival: Date(timeIntervalSince1970: 1_700_000_060))))
    }

    func testAreaAndCreditChangesInvalidate() {
        let rings = [[CGPoint.zero, CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10), CGPoint.zero]]
        let park = ProjectedArea(rings: rings, kind: .park)
        let water = ProjectedArea(rings: rings, kind: .water)
        XCTAssertNotEqual(key(frame()), key(frame(attributed: true)))
        XCTAssertNotEqual(key(frame(areas: [park])), key(frame(areas: [water])))
        XCTAssertEqual(key(frame(areas: [park])), key(frame(areas: [park])))
    }

    func testRoadLayerChangesInvalidate() {
        let points: [CGPoint] = [.init(x: 100, y: 100), .init(x: 200, y: 200)]
        let road = ProjectedRoad(points: points, name: "Oak", kind: .major)
        let renamed = ProjectedRoad(points: points, name: "Elm", kind: .major)
        let changed = ProjectedRoad(points: points, name: "Oak", kind: .minor)
        XCTAssertNotEqual(key(frame()), key(frame(roads: [road])))
        XCTAssertNotEqual(key(frame(roads: [road])), key(frame(roads: [renamed])))
        XCTAssertNotEqual(key(frame(roads: [road])), key(frame(roads: [changed])))
    }

    func testMapFrameCountsTrackEligibleRedrawsAndRestorations() {
        let road = ProjectedRoad(points: [.zero, CGPoint(x: 10, y: 10)], name: nil, kind: .local)
        let area = ProjectedArea(rings: [[.zero, CGPoint(x: 10, y: 0), CGPoint(x: 0, y: 10), .zero]], kind: .park)
        var counts = MapFrameCounts()
        // Startup without detail is not a loss or a restoration.
        counts.record(frame())
        counts.record(frame(status: .tracking, roads: [road]))
        counts.record(frame(status: .uncertain))
        counts.record(frame(status: .wrongWay, areas: [area]))
        counts.record(frame(status: .offRoute))
        counts.record(frame(status: .offRoute))
        counts.record(frame(status: .arrived, roads: [road]))
        counts.record(frame(status: .tracking, areas: [area]))
        counts.record(frame(status: .tracking, roads: [road]))
        XCTAssertEqual(counts.detailed, 4)
        XCTAssertEqual(counts.routeOnly, 3)
        XCTAssertEqual(counts.restorations, 1)
    }

    func testStatsDefaultAndExplicitMapCounts() {
        let empty = RideStats(rendered: 0, sent: 0, streaming: false, card: nil)
        XCTAssertEqual(empty.mapFrames.detailed, 0)
        var counts = MapFrameCounts()
        counts.record(frame(areas: [ProjectedArea(rings: [[.zero, CGPoint(x: 1, y: 1), .zero]], kind: .water)]))
        let stats = RideStats(rendered: 1, sent: 0, streaming: false, card: nil, mapFrames: counts)
        XCTAssertEqual(stats.mapFrames.detailed, 1)
        XCTAssertEqual(stats.mapFrames.routeOnly, 0)
        XCTAssertEqual(stats.mapFrames.restorations, 0)
    }

    func testLocationExpiryChangesKeyAndUncertainScreenCanBeReused() throws {
        let points = try [0.0, 0.01].map { try RouteCoordinate(latitude: 0, longitude: $0) }
        let route = try RouteModel(name: "Route", coordinates: points, steps: [],
                                   totalDistance: 1112, expectedTravelTime: 120)
        var geometry = try GeometrySession(route: route)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        geometry.receive(RideFix(coordinate: points[0], timestamp: now, accuracy: 3, speed: 0),
                         course: nil, now: now)
        let fresh = geometry.frame(at: now)
        let expired = geometry.frame(at: now.addingTimeInterval(11))
        let later = geometry.frame(at: now.addingTimeInterval(12))
        XCTAssertEqual(fresh.card.progress.status, .tracking)
        XCTAssertEqual(expired.card.progress.status, .uncertain)
        XCTAssertNotEqual(key(fresh), key(expired))
        XCTAssertEqual(key(expired), key(later))
    }
}

extension FrameReuseTests {
    func testFollowingTurnInvalidatesArtwork() {
        let base = frame()
        func preview(_ kind: TurnKind, _ gap: Double) -> DashboardFrameKey {
            key(GeometryFrame(card: base.card, history: base.history, ahead: base.ahead,
                              metersPerPixel: base.metersPerPixel, heading: base.heading, turn: base.turn,
                              followingManeuver: Maneuver(kind: kind, road: nil, instruction: "Next"),
                              followingDistance: gap))
        }
        XCTAssertNotEqual(key(base), preview(.right, 80))
        XCTAssertNotEqual(preview(.right, 80), preview(.left, 80))
        XCTAssertNotEqual(preview(.right, 80), preview(.right, 100))
    }
}
