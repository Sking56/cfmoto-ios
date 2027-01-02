import Foundation
import NavGeometry
import NavManeuvers
import NavPlanning
import XCTest

final class FreeDriveTests: XCTestCase {
    private let time = Date(timeIntervalSince1970: 1_000)

    private func point(_ longitude: Double) throws -> RouteCoordinate {
        try RouteCoordinate(latitude: 37.78, longitude: longitude)
    }

    private func map() throws -> RoadMap {
        let data = Data("""
        {"type":"FeatureCollection","features":[
          {"type":"Feature","properties":{"class":"major","name":"Market"},
           "geometry":{"type":"LineString","coordinates":[[-122.42,37.78],[-122.40,37.78]]}}
        ]}
        """.utf8)
        return try RoadMap(geoJSON: data)
    }

    func testNoRouteAndNoFixIsUncertainThenMovesWithGPS() throws {
        var session = FreeDriveSession(roadMap: try map())
        let initial = session.frame(at: time)
        XCTAssertTrue(initial.mapOnly)
        XCTAssertEqual(initial.card.progress.status, .uncertain)
        XCTAssertTrue(initial.roads.isEmpty)
        let first = try point(-122.41)
        session.receive(RideFix(coordinate: first, timestamp: time, accuracy: 4, speed: 12),
                        course: 90, now: time)
        let frame = session.frame(at: time)
        XCTAssertTrue(frame.mapOnly)
        XCTAssertEqual(frame.card.progress.status, .tracking)
        XCTAssertEqual(frame.heading, 90, accuracy: 0.001)
        XCTAssertFalse(frame.roads.isEmpty)
        XCTAssertTrue(frame.history.isEmpty && frame.ahead.isEmpty)
        XCTAssertNil(frame.turn)
        XCTAssertEqual(frame.card.progress.speed, 12)
        let later = time.addingTimeInterval(1)
        session.receive(RideFix(coordinate: try point(-122.4099), timestamp: later, accuracy: 4, speed: 12),
                        course: 90, now: later)
        let moved = session.frame(at: later)
        XCTAssertNotEqual(frame.roads.first?.points, moved.roads.first?.points)
        XCTAssertTrue(moved.mapOnly)
    }

    func testStaleAndOutOfOrderFixesAndRecoveryWithoutTiles() throws {
        var session = FreeDriveSession()
        let fix = RideFix(coordinate: try point(-122.41), timestamp: time, accuracy: 4, speed: 5)
        session.receive(fix, course: 90, now: time)
        session.receive(RideFix(coordinate: try point(-122.40), timestamp: time, accuracy: 4, speed: 20),
                        course: 270, now: time)
        XCTAssertEqual(session.frame(at: time).heading, 90, accuracy: 0.001)
        let stale = session.frame(at: time.addingTimeInterval(11))
        XCTAssertEqual(stale.card.progress.status, .uncertain)
        XCTAssertTrue(stale.mapOnly)
        XCTAssertTrue(stale.roads.isEmpty && stale.areas.isEmpty)
        let later = time.addingTimeInterval(12)
        session.receive(RideFix(coordinate: try point(-122.40), timestamp: later, accuracy: 4, speed: 5),
                        course: 90, now: later)
        let recovered = session.frame(at: later)
        XCTAssertEqual(recovered.card.progress.status, .tracking)
        XCTAssertTrue(recovered.mapOnly)
        XCTAssertTrue(recovered.roads.isEmpty)
        session.updateRoadMap(try map())
        XCTAssertFalse(session.frame(at: later).roads.isEmpty)
        session.updateRoadMap(nil)
        XCTAssertTrue(session.frame(at: later).roads.isEmpty)
    }

    func testMapOnlyArtworkRendersWithoutNavigationOrTiles() throws {
        var session = FreeDriveSession()
        session.receive(RideFix(coordinate: try point(-122.41), timestamp: time, accuracy: 4, speed: 0),
                        course: nil, now: time)
        for frame in [session.frame(at: time), session.frame(at: time.addingTimeInterval(11))] {
            let image = try GeometryRenderer().render(frame, theme: .dark, units: .metric)
            XCTAssertEqual(image.width, 800)
            XCTAssertEqual(image.height, 400)
            XCTAssertTrue(frame.mapOnly)
        }
    }
}
