import Foundation
import NavPlanning
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import NavGeometry
import XCTest

final class CensusRoadProviderTests: XCTestCase {
    private let cell = RoadCell(x: -6120, y: 1888)

    private func collection(_ features: String, extra: String = "") -> Data {
        Data(#"{"type":"FeatureCollection","features":[\#(features)]\#(extra)}"#.utf8)
    }

    private func feature(_ type: String, _ coordinates: String, name: String = "Main") -> String {
        #"{"type":"Feature","properties":{"NAME":"\#(name)","MTFCC":"S1100"},"geometry":{"type":"\#(type)","coordinates":\#(coordinates)}}"#
    }

    private func normalize(_ data: Data, kind: RoadKind = .major) throws -> Data {
        try CensusRoadProvider.normalize([(data, kind)], cell: cell)
    }

    func testRequestIsBoundedEnvelopeInWGS84() throws {
        for layer in [2, 6, 8] {
            let request = try CensusRoadProvider.request(cell, layer: layer)
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.host, "tigerweb.geo.census.gov")
            XCTAssertEqual(url.path, "/arcgis/rest/services/TIGERweb/Transportation/MapServer/\(layer)/query")
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)
            let query = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            let values = Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value ?? "") })
            XCTAssertEqual(values["geometryType"], "esriGeometryEnvelope")
            XCTAssertEqual(values["inSR"], "4326")
            XCTAssertEqual(values["outSR"], "4326")
            XCTAssertEqual(values["spatialRel"], "esriSpatialRelIntersects")
            XCTAssertEqual(values["outFields"], "NAME,MTFCC")
            XCTAssertEqual(values["returnGeometry"], "true")
            XCTAssertEqual(values["f"], "geojson")
            XCTAssertNil(values["resultRecordCount"])
            let bounds = try XCTUnwrap(values["geometry"]).split(separator: ",").compactMap { Double($0) }
            XCTAssertEqual(bounds, [cell.west, cell.south, cell.east, cell.north])
        }
        XCTAssertThrowsError(try CensusRoadProvider.request(cell, layer: 1))
        XCTAssertThrowsError(try CensusRoadProvider.request(RoadCell(x: 100_000, y: 0), layer: 2))
    }

    func testSanFranciscoQueryEncodingAndLayerMapping() throws {
        let sf = RoadCell(x: -6121, y: 1889)
        let request = try CensusRoadProvider.request(sf, layer: 8)
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedQuery,
                       "where=1%3D1&geometry=-122.42%2C37.78%2C-122.40%2C37.80&geometryType=esriGeometryEnvelope&inSR=4326&spatialRel=esriSpatialRelIntersects&outFields=NAME%2CMTFCC&returnGeometry=true&outSR=4326&f=geojson")
        XCTAssertEqual(CensusRoadProvider.layers.map { $0.0 }, [2, 6, 8])
        XCTAssertEqual(CensusRoadProvider.layers.map { $0.1 }, [.major, .major, .local])
    }

    func testRetryOnlyTransientConnectionFailuresOnce() async throws {
        for code in [URLError.Code.networkConnectionLost, .timedOut] {
            let probe = RetryProbe([code])
            let data = try await CensusRoadProvider.withRetry { try await probe.call() }
            XCTAssertEqual(data, Data([1]))
            let attempts = await probe.attempts
            XCTAssertEqual(attempts, 2)
        }
        let exhausted = RetryProbe([.timedOut, .timedOut])
        do {
            _ = try await CensusRoadProvider.withRetry { try await exhausted.call() }
            XCTFail("Expected timeout")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .timedOut)
        }
        let attempts = await exhausted.attempts
        XCTAssertEqual(attempts, 2)

        for code in [URLError.Code.cancelled, .badServerResponse, .userAuthenticationRequired] {
            let probe = RetryProbe([code])
            do {
                _ = try await CensusRoadProvider.withRetry { try await probe.call() }
                XCTFail("Expected failure")
            } catch let error as URLError {
                XCTAssertEqual(error.code, code)
            }
            let attempts = await probe.attempts
            XCTAssertEqual(attempts, 1)
        }
        let http = RetryProbe([])
        do {
            _ = try await CensusRoadProvider.withRetry {
                _ = try await http.call()
                throw CensusRoadError.http
            }
            XCTFail("Expected HTTP failure")
        } catch CensusRoadError.http {}
        let httpAttempts = await http.attempts
        XCTAssertEqual(httpAttempts, 1)
    }

    func testNormalizesAndClipsMultiLines() throws {
        let w = cell.west
        let s = cell.south
        let multi = feature("MultiLineString",
                            "[[[\(w - 0.01),\(s + 0.005)],[\(w + 0.01),\(s + 0.005)]],[[\(w + 0.012),\(s + 0.01)],[\(w + 0.018),\(s + 0.01)]]]")
        let line = feature("LineString", "[[\(w + 0.002),\(s + 0.002)],[\(w + 0.004),\(s + 0.004)]]")
        let result = try CensusRoadProvider.normalize([
            (collection(multi), .major), (collection(line), .local), (collection(line), .minor)
        ], cell: cell)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: result) as? [String: Any])
        let features = try XCTUnwrap(root["features"] as? [[String: Any]])
        XCTAssertEqual(features.count, 4)
        let props = features.compactMap { $0["properties"] as? [String: String] }
        XCTAssertEqual(props.map { $0["class"] }, ["major", "major", "local", "minor"])
        XCTAssertEqual(props.first?["name"], "Main")
        let geometry = try XCTUnwrap(features.first?["geometry"] as? [String: Any])
        XCTAssertEqual(geometry["type"] as? String, "LineString")
        let coords = try XCTUnwrap(geometry["coordinates"] as? [[Double]])
        XCTAssertEqual(try XCTUnwrap(coords.first).first ?? 0, cell.west, accuracy: 1e-9)
        let map = try RoadMap(geoJSON: result)
        let center = try RouteCoordinate(latitude: s + 0.01, longitude: w + 0.01)
        XCTAssertFalse(map.visible(in: RouteViewport(center: center, heading: 0, metersPerPixel: 10)).isEmpty)
    }

    func testRejectsErrorsPartialAndMalformedResponses() throws {
        let bad: [Data] = [
            Data("not json".utf8),
            Data(#"{"error":{"code":400}}"#.utf8),
            collection("", extra: #", "exceededTransferLimit":true"#),
            collection("", extra: #", "exceededTransferLimit":"unknown""#),
            collection(feature("Point", "[0,0]")),
            collection(feature("LineString", "[[0,0]]")),
            collection(feature("LineString", "[[true,0],[1,0]]")),
            collection(feature("LineString", "[[181,0],[1,0]]")),
            collection(feature("LineString", "[[0,91],[1,0]]")),
            collection(feature("LineString", "[[0,0],[1e999,0]]")),
            collection(feature("MultiLineString", "[]")),
            Data(repeating: 32, count: CensusRoadProvider.responseLimit + 1)
        ]
        for response in bad { XCTAssertThrowsError(try normalize(response)) }
        let page = Array(repeating: feature("LineString", "[[0,0],[0.001,0]]"), count: 2_000)
        XCTAssertThrowsError(try normalize(collection(page.joined(separator: ","))))
    }

    func testEmptyAndOutsideResponsesAndLongNames() throws {
        let empty = try normalize(collection(""))
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: empty) as? [String: Any])
        XCTAssertEqual((root["features"] as? [Any])?.count, 0)
        let outside = try normalize(collection(feature("LineString", "[[0,0],[1,0]]")))
        let outsideRoot = try XCTUnwrap(JSONSerialization.jsonObject(with: outside) as? [String: Any])
        XCTAssertEqual((outsideRoot["features"] as? [Any])?.count, 0)
        let line = "[[\(cell.west),\(cell.south + 0.001)],[\(cell.west + 0.001),\(cell.south + 0.001)]]"
        let result = try normalize(collection(feature("LineString", line, name: String(repeating: "é", count: 65))))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: result) as? [String: Any])
        let item = try XCTUnwrap((object["features"] as? [[String: Any]])?.first)
        let props = try XCTUnwrap(item["properties"] as? [String: String])
        XCTAssertNil(props["name"])
    }

    func testCancelledFetchDoesNotStartNetwork() async {
        let cell = self.cell
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await CensusRoadProvider().fetch(cell)
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
        } catch {
            XCTFail("Expected cancellation, got \(error)")
        }
    }
}

private actor RetryProbe {
    private var failures: [URLError.Code]
    private(set) var attempts = 0

    init(_ failures: [URLError.Code]) {
        self.failures = failures
    }

    func call() throws -> Data {
        attempts += 1
        if !failures.isEmpty { throw URLError(failures.removeFirst()) }
        return Data([1])
    }
}
