import Foundation
import NavGeometry
import XCTest

final class VectorDecoderTests: XCTestCase {
    private let tile = VectorTile(x: 2621, y: 6332)

    private func integer(_ value: UInt64) -> [UInt8] {
        var n = value
        var bytes: [UInt8] = []
        while n >= 128 {
            bytes.append(UInt8(n & 127) | 128)
            n >>= 7
        }
        bytes.append(UInt8(n))
        return bytes
    }

    private func number(_ field: UInt64, _ value: UInt64) -> [UInt8] {
        integer(field << 3) + integer(value)
    }

    private func bytes(_ field: UInt64, _ value: [UInt8]) -> [UInt8] {
        integer(field << 3 | 2) + integer(UInt64(value.count)) + value
    }

    private func text(_ field: UInt64, _ value: String) -> [UInt8] {
        bytes(field, Array(value.utf8))
    }

    private func geometry(_ paths: [[(Int, Int)]], polygon: Bool) -> [UInt8] {
        var x = 0, y = 0
        var result: [UInt8] = []
        func delta(_ n: Int) -> [UInt8] {
            integer(UInt64(n >= 0 ? n * 2 : -n * 2 - 1))
        }
        for path in paths where path.count >= 2 {
            result += integer(9)
            result += delta(path[0].0 - x) + delta(path[0].1 - y)
            (x, y) = path[0]
            result += integer(UInt64((path.count - 1) << 3 | 2))
            for point in path.dropFirst() {
                result += delta(point.0 - x) + delta(point.1 - y)
                (x, y) = point
            }
            if polygon { result += integer(15) }
        }
        return result
    }

    private func feature(kind: UInt64, commands: [UInt8], tags: [UInt8] = []) -> [UInt8] {
        bytes(2, tags) + number(3, kind) + bytes(4, commands)
    }

    private func layer(_ name: String, features: [[UInt8]], keys: [String] = [],
                       values: [String] = [], extent: UInt64 = 4096) -> [UInt8] {
        var result = text(1, name)
        for feature in features { result += bytes(2, feature) }
        for key in keys { result += text(3, key) }
        for value in values { result += bytes(4, text(1, value)) }
        result += number(5, extent)
        result += number(15, 2)
        return bytes(3, result)
    }

    private func features(_ data: Data) throws -> [[String: Any]] {
        let result = try VectorDecoder.geoJSON(data, tile: tile)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: result) as? [String: Any])
        XCTAssertEqual(root["type"] as? String, "FeatureCollection")
        return try XCTUnwrap(root["features"] as? [[String: Any]])
    }

    func testRoadNamesMatchReversedSegmentsAcrossExtents() throws {
        let road = feature(kind: 2, commands: geometry([[(10, 20), (30, 40)]], polygon: false),
                           tags: [0, 0])
        let label = feature(kind: 2, commands: geometry([[(60, 80), (20, 40)]], polygon: false),
                            tags: [0, 0])
        let tileData = layer("transportation", features: [road], keys: ["class"], values: ["primary"]) +
            layer("transportation_name", features: [label], keys: ["name"], values: ["Market"], extent: 8192)
        let result = try features(Data(tileData))
        XCTAssertEqual(result.count, 1)
        let props = try XCTUnwrap(result.first?["properties"] as? [String: String])
        XCTAssertEqual(props["class"], "major")
        XCTAssertEqual(props["name"], "Market")
        XCTAssertEqual((result.first?["geometry"] as? [String: Any])?["type"] as? String, "LineString")
    }

    func testPolygonHolesAndLandcoverClassification() throws {
        let outer = [(0, 0), (100, 0), (100, 100), (0, 100)]
        let hole = [(20, 20), (20, 80), (80, 80), (80, 20)]
        let building = feature(kind: 3, commands: geometry([outer, hole], polygon: true))
        let park = feature(kind: 3, commands: geometry([outer], polygon: true), tags: [0, 0])
        let farmland = feature(kind: 3, commands: geometry([outer], polygon: true), tags: [0, 0])
        let data = layer("building", features: [building]) +
            layer("water", features: [building]) +
            layer("landcover", features: [park], keys: ["class"], values: ["wood"]) +
            layer("landuse", features: [farmland], keys: ["class"], values: ["farmland"])
        let result = try features(Data(data))
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result.compactMap { ($0["properties"] as? [String: String])?["class"] },
                       ["building", "water", "park"])
        let geometry = try XCTUnwrap(result.first?["geometry"] as? [String: Any])
        XCTAssertEqual(geometry["type"] as? String, "Polygon")
        let rings = try XCTUnwrap(geometry["coordinates"] as? [[[Double]]])
        XCTAssertEqual(rings.count, 2)
        for ring in rings {
            XCTAssertEqual(ring.count, 5)
            XCTAssertEqual(ring.first, ring.last)
        }
    }

    func testMultipleExteriorsAndSkippedRail() throws {
        let a = [(0, 0), (10, 0), (10, 10), (0, 10)]
        let b = [(20, 20), (30, 20), (30, 30), (20, 30)]
        let areas = feature(kind: 3, commands: geometry([a, b], polygon: true))
        let rail = feature(kind: 2, commands: geometry([[(0, 0), (10, 10)]], polygon: false), tags: [0, 0])
        let data = layer("building", features: [areas]) +
            layer("transportation", features: [rail], keys: ["class"], values: ["rail"])
        XCTAssertEqual(try features(Data(data)).count, 2)
    }

    func testRejectsMalformedAndOversizedInput() throws {
        let invalid: [Data] = [
            Data([0x80]),
            Data(Array(repeating: 0xff, count: 11)),
            Data([0x1a, 0x05, 0x00]),
            Data([0]),
            Data(layer("transportation", features: [
                feature(kind: 2, commands: [9, 0, 0, 10, 0])
            ])),
            Data(layer("building", features: [
                feature(kind: 3, commands: geometry([[(0, 0), (10, 0), (10, 10)]], polygon: false))
            ])),
            Data(layer("transportation", features: [
                feature(kind: 2, commands: [9, 0, 0, 10, 0, 0], tags: [0, 0])
            ])),
            Data(layer("building", features: [], extent: 0)),
            Data(repeating: 0, count: 8 * 1024 * 1024 + 1)
        ]
        for data in invalid {
            XCTAssertThrowsError(try VectorDecoder.geoJSON(data, tile: tile))
        }
        XCTAssertThrowsError(try VectorDecoder.geoJSON(Data(), tile: VectorTile(x: -1, y: 0)))
        XCTAssertThrowsError(try VectorDecoder.geoJSON(Data(), tile: VectorTile(x: 0, y: 16_384)))
    }

    func testRejectsHoleWithoutExterior() throws {
        let hole = [(0, 0), (0, 10), (10, 10), (10, 0)]
        let item = feature(kind: 3, commands: geometry([hole], polygon: true))
        XCTAssertThrowsError(try VectorDecoder.geoJSON(Data(layer("water", features: [item])), tile: tile))
    }

    func testEmptyTileProducesEmptyCollection() throws {
        XCTAssertTrue(try features(Data()).isEmpty)
    }
}
