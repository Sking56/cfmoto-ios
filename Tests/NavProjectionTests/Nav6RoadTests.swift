import Foundation
import NavGeometry
import NavManeuvers
import NavPlanning
@_spi(Testing) import NavProjection
import XCTest

final class Nav6RoadTests: XCTestCase {
    func testRoadsUseSameViewportAndSurviveReplacementWithoutStaleGuidance() throws {
        let data = Data(#"{"type":"FeatureCollection","features":[{"type":"Feature","properties":{"name":"Harbor"},"geometry":{"type":"LineString","coordinates":[[0.001,0.003],[0,0.01]]}}]}"#.utf8)
        let map = try RoadMap(geoJSON: data)
        let origin = try RouteCoordinate(latitude: 0, longitude: 0)
        let point = try RouteCoordinate(latitude: 0.003, longitude: 0.001)
        let end = try RouteCoordinate(latitude: 0.01, longitude: 0)
        func route(_ start: RouteCoordinate) throws -> RouteModel {
            try RouteModel(name: "Example", coordinates: [start, end], steps: [],
                           totalDistance: 1000, expectedTravelTime: 90)
        }
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let fix = RideFix(coordinate: point, timestamp: now, accuracy: 4, speed: 10)
        var session = try GeometrySession(route: route(origin), roadMap: map)
        session.receive(fix, course: 0, now: now)
        let deviation = session.frame(at: now)
        XCTAssertEqual(deviation.card.progress.status, .offRoute)
        XCTAssertEqual(deviation.roads.first?.points.first, CGPoint(x: 400, y: 259))
        var replaced = try XCTUnwrap(session.replacement(route: route(point), latest: fix,
                                                          fix: fix, course: 0, now: now))
        let frame = replaced.frame(at: now)
        XCTAssertEqual(frame.card.progress.status, .tracking)
        XCTAssertEqual(frame.roads.first?.name, "Harbor")
        XCTAssertEqual(frame.roads.first?.points.first, frame.ahead.first)
        let stale = replaced.frame(at: now.addingTimeInterval(11))
        XCTAssertTrue(stale.roads.isEmpty)
        XCTAssertEqual(stale.card.progress.status, .uncertain)
    }
}
