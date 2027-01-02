import CoreFoundation
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum CensusRoadError: Error {
    case invalidCell, invalidResponse, truncated, limitExceeded, http
}

/// Fetches the three TIGERweb road layers serially for one small geographic cell.
public struct CensusRoadProvider: RoadProviding, Sendable {
    static let responseLimit = 2 * 1024 * 1024
    static let layers: [(Int, RoadKind)] = [(2, .major), (6, .major), (8, .local)]
    private static let endpoint = "https://tigerweb.geo.census.gov/arcgis/rest/services/TIGERweb/Transportation/MapServer"

    public init() {}

    public func fetch(_ cell: RoadCell) async throws -> Data {
        var responses: [(Data, RoadKind)] = []
        for (layer, kind) in Self.layers {
            try Task.checkCancellation()
            let request = try Self.request(cell, layer: layer)
            let data = try await Self.withRetry {
                try await CensusResponse().load(request)
            }
            responses.append((data, kind))
        }
        try Task.checkCancellation()
        let result = try Self.normalize(responses, cell: cell)
        try Task.checkCancellation()
        return result
    }

    static func request(_ cell: RoadCell, layer: Int) throws -> URLRequest {
        guard [2, 6, 8].contains(layer),
              cell.west.isFinite, cell.east.isFinite, cell.south.isFinite, cell.north.isFinite,
              cell.west >= -180, cell.east <= 180, cell.south >= -90, cell.north <= 90,
              cell.east > cell.west, cell.north > cell.south,
              cell.east - cell.west <= 0.02000001, cell.north - cell.south <= 0.02000001,
              var url = URLComponents(string: "\(endpoint)/\(layer)/query") else {
            throw CensusRoadError.invalidCell
        }
        let locale = Locale(identifier: "en_US_POSIX")
        let envelope = [cell.west, cell.south, cell.east, cell.north]
            .map { String(format: "%.2f", locale: locale, $0 == 0 ? 0.0 : $0) }
            .joined(separator: ",")
        // Encode query values with RFC 3986 unreserved characters only.
        // In particular, the equals sign in the predicate and commas in
        // the envelope and field list are percent encoded.
        let items = [
            ("where", "1=1"), ("geometry", envelope),
            ("geometryType", "esriGeometryEnvelope"), ("inSR", "4326"),
            ("spatialRel", "esriSpatialRelIntersects"), ("outFields", "NAME,MTFCC"),
            ("returnGeometry", "true"), ("outSR", "4326"), ("f", "geojson")
        ]
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var encoded: [String] = []
        for (key, value) in items {
            guard let escaped = value.addingPercentEncoding(withAllowedCharacters: unreserved) else {
                throw CensusRoadError.invalidCell
            }
            encoded.append("\(key)=\(escaped)")
        }
        url.percentEncodedQuery = encoded.joined(separator: "&")
        guard let address = url.url else { throw CensusRoadError.invalidCell }
        var request = URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.httpMethod = "GET"
        return request
    }

    /// One immediate retry for a dropped connection or timeout. HTTP errors,
    /// decoding failures and cancellation are never retried.
    static func withRetry(_ operation: () async throws -> Data) async throws -> Data {
        try Task.checkCancellation()
        do {
            return try await operation()
        } catch let error as URLError where error.code == .networkConnectionLost || error.code == .timedOut {
            try Task.checkCancellation()
            return try await operation()
        }
    }

    /// Clips roads to the requested cell before emitting RoadMap-compatible lines.
    static func normalize(_ responses: [(Data, RoadKind)], cell: RoadCell) throws -> Data {
        _ = try request(cell, layer: 2) // Validate bounds for offline callers too.
        var features: [[String: Any]] = []
        var sourcePositions = 0
        var outputPositions = 0
        for (data, kind) in responses {
            try Task.checkCancellation()
            guard data.count <= responseLimit else { throw CensusRoadError.limitExceeded }
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  root["error"] == nil, root["type"] as? String == "FeatureCollection",
                  let items = root["features"] as? [[String: Any]] else {
                throw CensusRoadError.invalidResponse
            }
            if let flag = root["exceededTransferLimit"], (flag as? Bool) != false {
                throw CensusRoadError.truncated
            }
            // A full requested page may have been truncated even if the flag is absent.
            guard items.count < 2_000 else { throw CensusRoadError.truncated }
            for item in items {
                try Task.checkCancellation()
                guard item["type"] as? String == "Feature", item["error"] == nil,
                      let geometry = item["geometry"] as? [String: Any],
                      let type = geometry["type"] as? String else { throw CensusRoadError.invalidResponse }
                let lines: [[[NSNumber]]]
                switch type {
                case "LineString":
                    guard let line = geometry["coordinates"] as? [[NSNumber]] else {
                        throw CensusRoadError.invalidResponse
                    }
                    lines = [line]
                case "MultiLineString":
                    guard let multi = geometry["coordinates"] as? [[[NSNumber]]] else {
                        throw CensusRoadError.invalidResponse
                    }
                    lines = multi
                default: throw CensusRoadError.invalidResponse
                }
                guard !lines.isEmpty else { throw CensusRoadError.invalidResponse }
                let properties = item["properties"] as? [String: Any] ?? [:]
                let rawName = properties["NAME"] as? String
                let name = rawName.flatMap { $0.utf8.count <= 128 ? $0 : nil }
                for line in lines {
                    guard line.count >= 2, line.count <= 50_000 - sourcePositions else {
                        throw CensusRoadError.limitExceeded
                    }
                    sourcePositions += line.count
                    var points: [CGPoint] = []
                    func emit() throws {
                        if points.count >= 2 {
                            guard features.count < 10_000, points.count <= 50_000 - outputPositions else {
                                throw CensusRoadError.limitExceeded
                            }
                            outputPositions += points.count
                            var props = ["class": kind.rawValue]
                            if let name { props["name"] = name }
                            features.append(["type": "Feature", "properties": props,
                                             "geometry": ["type": "LineString",
                                                          "coordinates": points.map { [Double($0.x), Double($0.y)] }]])
                        }
                        points.removeAll(keepingCapacity: true)
                    }
                    var previous: CGPoint?
                    for position in line {
                        guard (2...3).contains(position.count),
                              position.allSatisfy({ CFGetTypeID($0) != CFBooleanGetTypeID() && $0.doubleValue.isFinite }) else {
                            throw CensusRoadError.invalidResponse
                        }
                        let lon = position[0].doubleValue
                        let lat = position[1].doubleValue
                        guard (-180...180).contains(lon), (-90...90).contains(lat) else {
                            throw CensusRoadError.invalidResponse
                        }
                        let point = CGPoint(x: lon, y: lat)
                        if let a = previous {
                            // Unwrap the short way across the date line, relative to this cell.
                            var x = point.x
                            if x - a.x > 180 { x -= 360 }
                            if x - a.x < -180 { x += 360 }
                            var ax = a.x
                            let middle = (ax + x) / 2
                            let center = (cell.west + cell.east) / 2
                            let shift = ((center - middle) / 360).rounded() * 360
                            ax += shift
                            x += shift
                            if let (start, end) = clip(CGPoint(x: ax, y: a.y), CGPoint(x: x, y: point.y), cell: cell),
                               start != end {
                                if let last = points.last, hypot(last.x - start.x, last.y - start.y) < 1e-10 {
                                    points.append(end)
                                } else {
                                    try emit()
                                    points = [start, end]
                                }
                            } else {
                                try emit()
                            }
                        }
                        previous = point
                    }
                    try emit()
                }
            }
        }
        let result = try JSONSerialization.data(withJSONObject: ["type": "FeatureCollection", "features": features])
        guard result.count <= 4 * 1024 * 1024 else { throw CensusRoadError.limitExceeded }
        // Enforce RoadMap's index-reference budget as well as its input limits.
        // Empty cells remain valid provider responses and need no RoadMap.
        if !features.isEmpty { _ = try RoadMap(geoJSON: result) }
        return result
    }

    private static func clip(_ a: CGPoint, _ b: CGPoint, cell: RoadCell) -> (CGPoint, CGPoint)? {
        let dx = b.x - a.x
        let dy = b.y - a.y
        var low: CGFloat = 0
        var high: CGFloat = 1
        for (p, q) in [(-dx, a.x - cell.west), (dx, cell.east - a.x),
                       (-dy, a.y - cell.south), (dy, cell.north - a.y)] {
            if p == 0 {
                if q < 0 { return nil }
            } else {
                let t = q / p
                if p < 0 { low = max(low, t) } else { high = min(high, t) }
                if low > high { return nil }
            }
        }
        func point(_ t: CGFloat) -> CGPoint {
            CGPoint(x: min(cell.east, max(cell.west, a.x + t * dx)),
                    y: min(cell.north, max(cell.south, a.y + t * dy)))
        }
        return (point(low), point(high))
    }
}

/// A per-request ephemeral session with a streaming byte limit. Delegate
/// callbacks are serialized by URLSession's default delegate queue.
private final class CensusResponse: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionDataTask?
    private var session: URLSession?
    private var continuation: CheckedContinuation<Data, Error>?
    private var cancelled = false
    private var body = Data()
    private var failure: Error?

    func load(_ request: URLRequest) async throws -> Data {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let config = URLSessionConfiguration.ephemeral
                config.urlCache = nil
                config.httpCookieStorage = nil
                config.urlCredentialStorage = nil
                config.requestCachePolicy = .reloadIgnoringLocalCacheData
                config.timeoutIntervalForRequest = 12
                config.timeoutIntervalForResource = 15
                let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
                let task = session.dataTask(with: request)
                lock.lock()
                if cancelled {
                    lock.unlock()
                    session.invalidateAndCancel()
                    continuation.resume(throwing: CancellationError())
                    return
                }
                self.continuation = continuation
                self.session = session
                self.task = task
                lock.unlock()
                task.resume()
            }
        } onCancel: {
            self.cancel()
        }
    }

    private func cancel() {
        lock.lock()
        cancelled = true
        let task = self.task
        lock.unlock()
        task?.cancel()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            failure = CensusRoadError.http
            completionHandler(.cancel)
            return
        }
        guard response.expectedContentLength <= Int64(CensusRoadProvider.responseLimit) else {
            failure = CensusRoadError.limitExceeded
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard data.count <= CensusRoadProvider.responseLimit - body.count else {
            failure = CensusRoadError.limitExceeded
            dataTask.cancel()
            return
        }
        body.append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let continuation = self.continuation
        let cancelled = self.cancelled
        self.continuation = nil
        self.task = nil
        self.session = nil
        lock.unlock()
        session.finishTasksAndInvalidate()
        if cancelled { continuation?.resume(throwing: CancellationError()) }
        else if let failure = failure ?? error { continuation?.resume(throwing: failure) }
        else { continuation?.resume(returning: body) }
    }
}
