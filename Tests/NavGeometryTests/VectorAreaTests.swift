import Foundation
import NavGeometry
import NavPlanning
import NavManeuvers
import XCTest

final class VectorAreaTests: XCTestCase {
    private func collection(_ features: [String]) -> Data {
        Data("{\"type\":\"FeatureCollection\",\"features\":[\(features.joined(separator: ","))]}".utf8)
    }

    private func polygon(_ coordinates: String, kind: String = "water") -> String {
        "{\"type\":\"Feature\",\"properties\":{\"class\":\"\(kind)\"},\"geometry\":{\"type\":\"Polygon\",\"coordinates\":\(coordinates)}}"
    }

    private let rings = "[[[-0.001,-0.001],[0.001,-0.001],[0.001,0.001],[-0.001,0.001],[-0.001,-0.001]],[[0,0],[0.0002,0],[0.0002,0.0002],[0,0]]]"
    private let road = "{\"type\":\"Feature\",\"properties\":{\"class\":\"major\"},\"geometry\":{\"type\":\"LineString\",\"coordinates\":[[-0.001,0],[0.001,0]]}}"

    private func viewport(_ lat: Double = 0, _ lon: Double = 0) throws -> RouteViewport {
        RouteViewport(center: try RouteCoordinate(latitude: lat, longitude: lon), heading: 0, metersPerPixel: 1)
    }

    func testLeavingAndReenteringCachedWindowKeepsGuidance() throws {
        let map = try RoadMap(vectorGeoJSON: collection([road, polygon(rings)]))
        let points = try [0.0, 0.01].map { try RouteCoordinate(latitude: 0, longitude: $0) }
        let route = try RouteModel(name: "Sample", coordinates: points, steps: [],
                                   totalDistance: 1112, expectedTravelTime: 120)
        var session = try GeometrySession(route: route, roadMap: map)
        let now = Date()
        session.receive(RideFix(coordinate: points[0], timestamp: now, accuracy: 3, speed: 0),
                        course: nil, now: now)
        let initial = session.frame(at: now)
        XCTAssertFalse(initial.areas.isEmpty)
        XCTAssertFalse(initial.roads.isEmpty)
        session.updateRoadMap(nil)
        let missing = session.frame(at: now)
        XCTAssertTrue(missing.areas.isEmpty && missing.roads.isEmpty)
        XCTAssertFalse(missing.vectorAttribution)
        XCTAssertEqual(missing.ahead, initial.ahead)
        session.updateRoadMap(map)
        let restored = session.frame(at: now)
        XCTAssertTrue(restored.vectorAttribution)
        XCTAssertEqual(restored.areas.count, initial.areas.count)
        XCTAssertEqual(restored.roads.count, initial.roads.count)
    }

    func testVectorOnlyPolygonAndHoles() throws {
        let data = collection([polygon(rings)])
        XCTAssertThrowsError(try RoadMap(geoJSON: data))
        let map = try RoadMap(vectorGeoJSON: data)
        XCTAssertTrue(map.vectorAttribution)
        XCTAssertTrue(map.visible(in: try viewport()).isEmpty)
        let area = try XCTUnwrap(map.areas(in: viewport()).first)
        XCTAssertEqual(area.kind, .water)
        XCTAssertEqual(area.rings.map(\.count), [5, 4])
        XCTAssertEqual(area.rings[0].first, area.rings[0].last)
        XCTAssertTrue(map.areas(in: try viewport(1, 1)).isEmpty)
    }

    func testCompositeAndManualRoads() throws {
        let manual = try RoadMap(geoJSON: collection([road]))
        let vector = try RoadMap(vectorGeoJSON: collection([polygon(rings, kind: "park")]))
        XCTAssertFalse(manual.vectorAttribution)
        let composite = RoadMap(layers: [manual, RoadMap(layers: [vector])])
        let view = try viewport()
        XCTAssertTrue(composite.vectorAttribution)
        XCTAssertEqual(composite.visible(in: view).count, 1)
        XCTAssertEqual(composite.areas(in: view).first?.kind, .park)
        XCTAssertFalse(RoadMap(layers: [manual]).vectorAttribution)
    }

    func testRejectsInvalidPolygonsAndManualMixedInput() throws {
        for invalid in [
            polygon("[]"), polygon("[[[0,0],[1,0],[0,1]]]"),
            polygon("[[[0,0],[1,0],[0,1],[1,1]]]"),
            polygon("[[[0,0],[1,0],[true,1],[0,0]]]"),
            polygon("[[[0,0],[1,0],[0,91],[0,0]]]"),
            polygon("[[[0,0],[1,0],[0,1],[0,0]]]", kind: "unknown")
        ] {
            XCTAssertThrowsError(try RoadMap(vectorGeoJSON: collection([invalid])))
        }
        XCTAssertThrowsError(try RoadMap(geoJSON: collection([road, polygon(rings)])))
    }

    func testBusyVectorViewKeepsMajorRoads() throws {
        let minor = "{\"type\":\"Feature\",\"properties\":{\"class\":\"minor\"},\"geometry\":{\"type\":\"LineString\",\"coordinates\":[[-0.001,0],[0.001,0]]}}"
        let data = collection(Array(repeating: minor, count: 2_100) + [road])
        let view = try viewport()
        let vector = try RoadMap(vectorGeoJSON: data).visible(in: view)
        XCTAssertEqual(vector.first?.kind, .major)
        XCTAssertEqual(vector.reduce(0) { $0 + $1.points.count - 1 }, 2_000)
        XCTAssertTrue(try RoadMap(geoJSON: data).visible(in: view).isEmpty)
    }

    func testDateLinePolygonIsVisibleOnBothSides() throws {
        let data = collection([polygon("[[[179.999,-0.001],[-179.999,-0.001],[-179.999,0.001],[179.999,0.001],[179.999,-0.001]]]")])
        let map = try RoadMap(vectorGeoJSON: data)
        XCTAssertEqual(map.areas(in: try viewport(0, 179.9999)).count, 1)
        XCTAssertEqual(map.areas(in: try viewport(0, -179.9999)).count, 1)
        XCTAssertTrue(map.areas(in: try viewport()).isEmpty)
    }
}
