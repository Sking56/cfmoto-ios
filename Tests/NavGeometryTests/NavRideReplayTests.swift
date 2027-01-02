import CoreGraphics
import Foundation
import NavGeometry
import NavManeuvers
import NavPlanning
import XCTest

/// Fixed timestamps and coordinates drive the production sessions without GPS,
/// network access, wall-clock sleeps, or platform-specific image snapshots.
final class NavRideReplayTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func point(_ lat: Double, _ lon: Double) throws -> RouteCoordinate {
        try RouteCoordinate(latitude: lat, longitude: lon)
    }

    private func route() throws -> RouteModel {
        let a = try point(0, 0)
        let b = try point(0, 0.001)
        let c = try point(0.001, 0.001)
        let d = try point(0.001, 0.002)
        return try RouteModel(name: "Replay corner", coordinates: [a, b, c, d], steps: [
            RouteStep(instruction: "Depart", notice: nil, distance: 111, coordinates: [a, b]),
            RouteStep(instruction: "Turn left onto Oak", notice: nil, distance: 111, coordinates: [b, c]),
            RouteStep(instruction: "Turn right onto Pine", notice: nil, distance: 111, coordinates: [c, d]),
            RouteStep(instruction: "Arrive at destination", notice: nil, distance: 0, coordinates: [d])
        ], totalDistance: 333, expectedTravelTime: 33.3)
    }

    private func map() throws -> RoadMap {
        let json = Data("""
        {"type":"FeatureCollection","features":[
          {"type":"Feature","properties":{"class":"major","name":"Oak"},
           "geometry":{"type":"LineString","coordinates":[[0,0],[0.001,0],[0.001,0.001],[0.002,0.001]]}},
          {"type":"Feature","properties":{"class":"park"},
           "geometry":{"type":"Polygon","coordinates":[[[0.0002,0.0002],[0.0007,0.0002],[0.0007,0.0007],[0.0002,0.0002]]]}}
        ]}
        """.utf8)
        return try RoadMap(vectorGeoJSON: json)
    }

    private func assertRenders(_ frame: GeometryFrame, file: StaticString = #filePath, line: UInt = #line) throws {
        for theme in [CardTheme.daylight, .dark] {
            let image = try GeometryRenderer().render(frame, theme: theme, units: .metric)
            XCTAssertEqual(image.width, 800, file: file, line: line)
            XCTAssertEqual(image.height, 400, file: file, line: line)
            XCTAssertNotNil(image.dataProvider, file: file, line: line)
        }
    }

    func testGuidanceAndFreeDriveThroughTurnsAndMapLoss() throws {
        let route = try route()
        let geometry = try RouteGeometry(route: route)
        let map = try map()
        var guidance = try GeometrySession(route: route, roadMap: map)
        var free = FreeDriveSession(roadMap: map)
        var previousRemaining = geometry.length
        var sawTurn = false
        var sawMissingMap = false
        var sawRestoredMap = false

        // Twelve meters per second, with an explicit pause in map coverage.
        for index in 0...Int((geometry.length - 30) / 12) {
            let time = start.addingTimeInterval(Double(index))
            let distance = Double(index) * 12
            let fix = RideFix(coordinate: geometry.coordinate(at: distance), timestamp: time,
                              accuracy: 4, speed: 12)
            let course = geometry.bearing(at: distance)
            if index == 8 {
                guidance.updateRoadMap(nil)
                free.updateRoadMap(nil)
            } else if index == 12 {
                guidance.updateRoadMap(map)
                free.updateRoadMap(map)
            }
            guidance.receive(fix, course: course, now: time)
            free.receive(fix, course: course, now: time)
            let nav = guidance.frame(at: time)
            let mapFrame = free.frame(at: time)
            XCTAssertFalse(nav.mapOnly)
            XCTAssertTrue(mapFrame.mapOnly)
            XCTAssertEqual(nav.card.progress.status, .tracking)
            XCTAssertEqual(mapFrame.card.progress.status, .tracking)
            XCTAssertLessThanOrEqual(nav.card.progress.remaining, previousRemaining + 0.01)
            previousRemaining = nav.card.progress.remaining
            XCTAssertFalse(nav.ahead.isEmpty)
            XCTAssertTrue(mapFrame.ahead.isEmpty && mapFrame.history.isEmpty)
            XCTAssertNil(mapFrame.turn)
            XCTAssertTrue(nav.heading.isFinite && (0..<360).contains(nav.heading))
            XCTAssertTrue(mapFrame.heading.isFinite && (0..<360).contains(mapFrame.heading))
            if nav.card.maneuver.kind == .left || nav.card.maneuver.kind == .right { sawTurn = true }

            if (8..<12).contains(index) {
                sawMissingMap = true
                XCTAssertTrue(nav.roads.isEmpty && nav.areas.isEmpty)
                XCTAssertTrue(mapFrame.roads.isEmpty && mapFrame.areas.isEmpty)
                XCTAssertFalse(nav.vectorAttribution)
                XCTAssertFalse(mapFrame.vectorAttribution)
            } else if index >= 12 {
                sawRestoredMap = true
                XCTAssertTrue(nav.vectorAttribution)
                XCTAssertTrue(mapFrame.vectorAttribution)
                XCTAssertFalse(nav.roads.isEmpty)
                XCTAssertFalse(mapFrame.roads.isEmpty)
            }
            if index % 5 == 0 || index == 8 || index == 12 {
                try assertRenders(nav)
                try assertRenders(mapFrame)
            }
        }
        XCTAssertTrue(sawTurn && sawMissingMap && sawRestoredMap)

        let endTime = start.addingTimeInterval(40)
        let endFix = RideFix(coordinate: geometry.coordinate(at: geometry.length), timestamp: endTime,
                             accuracy: 4, speed: 0)
        guidance.receive(endFix, course: nil, now: endTime)
        free.receive(endFix, course: nil, now: endTime)
        let arrived = guidance.frame(at: endTime)
        XCTAssertEqual(arrived.card.progress.status, .arrived)
        XCTAssertTrue(arrived.ahead.isEmpty && arrived.history.isEmpty)
        XCTAssertEqual(arrived.card.progress.remaining, 0, accuracy: 0.01)
        XCTAssertEqual(free.frame(at: endTime).card.progress.status, .tracking)
        try assertRenders(arrived)
        try assertRenders(free.frame(at: endTime))
    }

    func testGPSGapsBadFixesAndRecovery() throws {
        let route = try route()
        var guidance = try GeometrySession(route: route, roadMap: map())
        var free = FreeDriveSession(roadMap: try map())
        let geometry = try RouteGeometry(route: route)
        let first = RideFix(coordinate: geometry.coordinate(at: 10), timestamp: start, accuracy: 3, speed: 10)
        guidance.receive(first, course: 90, now: start)
        free.receive(first, course: 90, now: start)

        let late = start.addingTimeInterval(11)
        // Duplicate, stale and future timestamps must not revive a stale fix.
        let future = RideFix(coordinate: geometry.coordinate(at: 80), timestamp: late.addingTimeInterval(2),
                             accuracy: 3, speed: 10)
        guidance.receive(first, course: 270, now: late)
        free.receive(first, course: 270, now: late)
        guidance.receive(future, course: 270, now: late)
        free.receive(future, course: 270, now: late)
        let staleNav = guidance.frame(at: late)
        let staleFree = free.frame(at: late)
        for frame in [staleNav, staleFree] {
            XCTAssertEqual(frame.card.progress.status, .uncertain)
            XCTAssertTrue(frame.ahead.isEmpty && frame.roads.isEmpty && frame.areas.isEmpty)
            XCTAssertNil(frame.turn)
            try assertRenders(frame)
        }

        // Free drive rejects unusable accuracy before replacing its last fix.
        let invalid = RideFix(coordinate: geometry.coordinate(at: 80), timestamp: late, accuracy: .nan, speed: 10)
        free.receive(invalid, course: 270, now: late)
        XCTAssertEqual(free.frame(at: late).card.progress.status, .uncertain)
        let recoveredTime = late.addingTimeInterval(1)
        let recovered = RideFix(coordinate: geometry.coordinate(at: 40), timestamp: recoveredTime,
                                accuracy: 3, speed: 10)
        guidance.receive(recovered, course: 90, now: recoveredTime)
        free.receive(recovered, course: 90, now: recoveredTime)
        XCTAssertEqual(guidance.frame(at: recoveredTime).card.progress.status, .tracking)
        XCTAssertEqual(free.frame(at: recoveredTime).card.progress.status, .tracking)
    }

    func testNorthWrapAcrossMovingAndStationaryFixes() throws {
        var free = FreeDriveSession()
        let coordinate = try point(0, 0)
        free.receive(RideFix(coordinate: coordinate, timestamp: start, accuracy: 3, speed: 12),
                     course: 359, now: start)
        let first = free.frame(at: start)
        let next = start.addingTimeInterval(1)
        free.receive(RideFix(coordinate: try point(0.0001, 0), timestamp: next, accuracy: 3, speed: 12),
                     course: 1, now: next)
        let wrapped = free.frame(at: next)
        func delta(_ a: Double, _ b: Double) -> Double {
            var d = (b - a).truncatingRemainder(dividingBy: 360)
            if d > 180 { d -= 360 }
            if d < -180 { d += 360 }
            return d
        }
        XCTAssertGreaterThan(delta(first.heading, wrapped.heading), 0)
        XCTAssertLessThan(delta(first.heading, wrapped.heading), 3)
        let stop = next.addingTimeInterval(1)
        free.receive(RideFix(coordinate: coordinate, timestamp: stop, accuracy: 3, speed: 0),
                     course: 180, now: stop)
        XCTAssertEqual(free.frame(at: stop).heading, wrapped.heading, accuracy: 0.001)
        try assertRenders(wrapped)
    }
}
