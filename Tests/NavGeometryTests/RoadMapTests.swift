import Foundation
import NavGeometry
import NavPlanning
import XCTest

final class RoadMapTests: XCTestCase {
    private func data(_ features: String) -> Data {
        Data("{\"type\":\"FeatureCollection\",\"features\":[\(features)]}".utf8)
    }

    private func feature(_ coordinates: String, properties: String = "{}") -> String {
        "{\"type\":\"Feature\",\"properties\":\(properties),\"geometry\":{\"type\":\"LineString\",\"coordinates\":\(coordinates)}}"
    }

    private func viewport(_ latitude: Double = 0, _ longitude: Double = 0,
                          heading: Double = 0, scale: Double = 1) throws -> RouteViewport {
        RouteViewport(center: try RouteCoordinate(latitude: latitude, longitude: longitude),
                      heading: heading, metersPerPixel: scale)
    }

    func testCrossingSegmentIsVisibleEvenWhenBothEndpointsAreOutside() throws {
        let map = try RoadMap(geoJSON: data(feature("[[-0.01,0],[0.01,0]]",
                                                       properties: "{\"name\":\"Market\",\"class\":\"major\"}")))
        let roads = map.visible(in: try viewport())
        XCTAssertEqual(roads.count, 1)
        let road = try XCTUnwrap(roads.first)
        XCTAssertEqual(road.name, "Market")
        XCTAssertEqual(road.kind, .major)
        XCTAssertEqual(try XCTUnwrap(road.points.first).x, 0, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(road.points.last).x, 800, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(road.points.first).y, 259, accuracy: 0.01)
    }

    func testCullsAndJoinsContiguousSegments() throws {
        let input = data([
            feature("[[-0.001,0],[0,0],[0.001,0]]", properties: "{\"class\":\"minor\"}"),
            feature("[[1,1],[1.001,1]]")
        ].joined(separator: ","))
        let map = try RoadMap(geoJSON: input)
        let roads = map.visible(in: try viewport(heading: 90))
        XCTAssertEqual(roads.count, 1)
        XCTAssertEqual(roads.first?.points.count, 3)
        XCTAssertEqual(roads.first?.kind, .minor)
        XCTAssertNil(roads.first?.name)
        XCTAssertTrue(map.visible(in: try viewport(30, 30)).isEmpty)
    }

    func testAntimeridianCrossingFromEitherSide() throws {
        let map = try RoadMap(geoJSON: data(feature("[[179.99,0],[-179.99,0]]")))
        for longitude in [179.999, -179.999] {
            let road = try XCTUnwrap(map.visible(in: viewport(0, longitude)).first)
            XCTAssertEqual(road.kind, .local)
            XCTAssertEqual(try XCTUnwrap(road.points.first).x, 0, accuracy: 0.01)
            XCTAssertEqual(try XCTUnwrap(road.points.last).x, 800, accuracy: 0.01)
        }
        XCTAssertTrue(map.visible(in: try viewport()).isEmpty)
    }

    func testDoesNotConnectSeparateVisibleRuns() throws {
        let map = try RoadMap(geoJSON: data(feature("[[0,0],[0.01,0],[0.01,0.01],[0,0.001]]")))
        XCTAssertEqual(map.visible(in: try viewport()).count, 2)
    }

    func testInvalidInputAndLimits() throws {
        for coordinates in [
            "[[0,0]]", "[[181,0],[0,0]]", "[[0,91],[0,0]]",
            "[[true,0],[0,0]]", "[[0,0],[1e999,0]]", "[[0,0],[11,0]]",
            "[[0,0],[0]]"
        ] {
            XCTAssertThrowsError(try RoadMap(geoJSON: data(feature(coordinates))), coordinates)
        }
        XCTAssertThrowsError(try RoadMap(geoJSON: Data("{}".utf8)))
        XCTAssertThrowsError(try RoadMap(geoJSON: Data(repeating: 32, count: 4 * 1024 * 1024 + 1)))
        let tooMany = Array(repeating: feature("[[0,0],[0.001,0]]"), count: 10_001)
        XCTAssertThrowsError(try RoadMap(geoJSON: data(tooMany.joined(separator: ","))))
    }

    func testDegenerateCollectionAndUnknownClass() throws {
        XCTAssertThrowsError(try RoadMap(geoJSON: data("")))
        XCTAssertThrowsError(try RoadMap(geoJSON: data(feature("[[0,0],[0,0],[0,0]]"))))
        XCTAssertThrowsError(try RoadMap(geoJSON: data(feature("[[180,0],[-180,0]]"))))
        XCTAssertThrowsError(try RoadMap(geoJSON: data(feature("[[0,90],[90,90]]"))))
        let map = try RoadMap(geoJSON: data(feature("[[0,0],[0.001,0]]",
                                                       properties: "{\"class\":\"unknown\"}")))
        XCTAssertEqual(map.visible(in: try viewport()).first?.kind, .local)
    }
}

extension RoadMapTests {
    func testDenseVisibleSegmentsFallBackToEmpty() throws {
        let one = feature("[[0,0],[0.0001,0]]")
        let map = try RoadMap(geoJSON: data(Array(repeating: one, count: 2_001).joined(separator: ",")))
        XCTAssertTrue(map.visible(in: try viewport()).isEmpty)
        let withinLimit = try RoadMap(geoJSON: data(Array(repeating: one, count: 2_000).joined(separator: ",")))
        XCTAssertEqual(withinLimit.visible(in: try viewport()).count, 2_000)
    }

    func testDenseCandidateAndWideViewportBudgets() throws {
        let one = feature("[[0,0],[0.0001,0]]")
        let map = try RoadMap(geoJSON: data(Array(repeating: one, count: 8_001).joined(separator: ",")))
        XCTAssertTrue(map.visible(in: try viewport()).isEmpty)
        XCTAssertTrue(map.visible(in: try viewport(scale: 100_000)).isEmpty)
    }

    func testOversizedNamesAreOmittedAndDegenerateSegmentsSkipped() throws {
        let name = String(repeating: "é", count: 65)
        let input = data(feature("[[0,0],[0,0],[0.001,0]]", properties: "{\"name\":\"\(name)\"}"))
        let road = try XCTUnwrap(RoadMap(geoJSON: input).visible(in: viewport()).first)
        XCTAssertNil(road.name)
        XCTAssertEqual(road.points.count, 2)
        let shortName = String(repeating: "é", count: 64)
        let short = data(feature("[[0,0],[0.001,0]]", properties: "{\"name\":\"\(shortName)\"}"))
        XCTAssertEqual(try RoadMap(geoJSON: short).visible(in: viewport()).first?.name, shortName)
    }
}
