import CoreFoundation
import Foundation
import NavPlanning

/// A bounded local GeoJSON road layer. The grid indexes individual segments,
/// including segments crossing the antimeridian.
public struct RoadMap: Sendable {
    private struct Segment: Sendable {
        let a: RouteCoordinate
        let b: RouteCoordinate
        let feature: Int
        let name: String?
        let kind: RoadKind
    }

    private static let maxBytes = 4 * 1024 * 1024
    private static let maxFeatures = 10_000
    private static let maxPositions = 50_000
    private static let maxReferences = 500_000
    private static let maxNameBytes = 128
    private static let maxVisibleSegments = 2_000
    private static let maxCandidates = 8_000
    private static let maxQueryReferences = 16_000
    private static let maxQueryCells = 4_096
    private static let longitudeCells = 72_000
    private static let latitudeCells = 36_000
    private static let cellsPerDegree = 200.0
    private static let radius = 6_371_008.8
    private let layers: [RoadMap]
    init(layers: [RoadMap]) {
        self.layers = layers
        segments = []
        grid = [:]
    }

    private let segments: [Segment]
    private let grid: [Int: [Int]]

    /// Requires a FeatureCollection of LineString features. Each position
    /// contains longitude, latitude and optionally altitude. Unknown classes
    /// default to local. Names over 128 UTF-8 bytes are omitted. Invalid or
    /// entirely degenerate input rejects the layer.
    public init(geoJSON: Data) throws {
        guard geoJSON.count <= Self.maxBytes,
              let root = try JSONSerialization.jsonObject(with: geoJSON) as? [String: Any],
              root["type"] as? String == "FeatureCollection",
              let features = root["features"] as? [[String: Any]],
              features.count <= Self.maxFeatures else { throw PlanningError.invalidInput }
        var segments: [Segment] = []
        var grid: [Int: [Int]] = [:]
        var positions = 0
        var references = 0
        for (featureIndex, feature) in features.enumerated() {
            guard feature["type"] as? String == "Feature",
                  let geometry = feature["geometry"] as? [String: Any],
                  geometry["type"] as? String == "LineString",
                  let coordinates = geometry["coordinates"] as? [[NSNumber]],
                  coordinates.count >= 2,
                  coordinates.count <= Self.maxPositions - positions else {
                throw PlanningError.invalidInput
            }
            positions += coordinates.count
            let properties = feature["properties"] as? [String: Any] ?? [:]
            let rawName = properties["name"] as? String
            let name = rawName.flatMap { $0.utf8.count <= Self.maxNameBytes ? $0 : nil }
            let kind = (properties["class"] as? String).flatMap(RoadKind.init(rawValue:)) ?? .local
            var previous: RouteCoordinate?
            for values in coordinates {
                guard (2...3).contains(values.count),
                      values.allSatisfy({ CFGetTypeID($0) != CFBooleanGetTypeID() && $0.doubleValue.isFinite })
                else { throw PlanningError.invalidInput }
                let point = try RouteCoordinate(latitude: values[1].doubleValue, longitude: values[0].doubleValue)
                if let a = previous {
                    let delta = Self.longitudeDelta(a.longitude, point.longitude)
                    if point.latitude == a.latitude &&
                        (delta == 0 || abs(point.latitude) == 90) {
                        previous = point
                        continue
                    }
                    // Local segments only. This also bounds grid insertion per segment.
                    guard abs(delta) <= 10, abs(point.latitude - a.latitude) <= 10 else {
                        throw PlanningError.invalidInput
                    }
                    let index = segments.count
                    segments.append(Segment(a: a, b: point, feature: featureIndex, name: name, kind: kind))
                    let y0 = Self.latitudeCell(min(a.latitude, point.latitude))
                    let y1 = Self.latitudeCell(max(a.latitude, point.latitude))
                    let x0 = Self.rawLongitudeCell(min(a.longitude, a.longitude + delta))
                    let x1 = Self.rawLongitudeCell(max(a.longitude, a.longitude + delta))
                    let needed = (y1 - y0 + 1) * (x1 - x0 + 1)
                    guard needed <= Self.maxReferences - references else { throw PlanningError.invalidInput }
                    references += needed
                    for y in y0...y1 {
                        for x in x0...x1 {
                            grid[Self.key(y, x), default: []].append(index)
                        }
                    }
                }
                previous = point
            }
        }
        guard !segments.isEmpty else { throw PlanningError.invalidInput }
        layers = []
        self.segments = segments
        self.grid = grid
    }

    /// Returns clipped, contiguous runs in the 800 × 400 pixel card space.
    /// Returns an empty layer if the query or visible segment budget is exceeded.
    public func visible(in viewport: RouteViewport) -> [ProjectedRoad] {
        if !layers.isEmpty {
            var roads: [ProjectedRoad] = []
            var count = 0
            for layer in layers {
                let visible = layer.visible(in: viewport)
                count += visible.reduce(0) { $0 + $1.points.count - 1 }
                guard count <= Self.maxVisibleSegments else { return [] }
                roads.append(contentsOf: visible)
            }
            return roads
        }
        let candidates = nearby(viewport)
        var visibleCount = 0
        var result: [ProjectedRoad] = []
        var points: [CGPoint] = []
        var previousIndex: Int?
        var feature: Int?
        func flush() {
            if points.count >= 2, let index = previousIndex {
                let segment = segments[index]
                result.append(ProjectedRoad(points: points, name: segment.name, kind: segment.kind))
            }
            points.removeAll(keepingCapacity: true)
            previousIndex = nil
            feature = nil
        }
        for index in candidates {
            let segment = segments[index]
            let a = viewport.project(segment.a)
            let b = viewport.project(segment.b)
            guard let (start, end) = Self.clip(a, b) else {
                flush()
                continue
            }
            visibleCount += 1
            guard visibleCount <= Self.maxVisibleSegments else { return [] }
            if let previousIndex,
               index == previousIndex + 1, feature == segment.feature,
               let last = points.last, hypot(last.x - start.x, last.y - start.y) < 0.001 {
                points.append(end)
            } else {
                flush()
                points = [start, end]
            }
            previousIndex = index
            feature = segment.feature
        }
        flush()
        return result
    }

    private static func longitudeDelta(_ a: Double, _ b: Double) -> Double {
        var d = b - a
        if d > 180 { d -= 360 }
        if d < -180 { d += 360 }
        return d
    }

    private static func latitudeCell(_ latitude: Double) -> Int {
        min(latitudeCells - 1, max(0, Int(floor((latitude + 90) * cellsPerDegree))))
    }

    private static func rawLongitudeCell(_ longitude: Double) -> Int {
        Int(floor((longitude + 180) * cellsPerDegree))
    }

    private static func key(_ y: Int, _ x: Int) -> Int {
        let wrapped = ((x % longitudeCells) + longitudeCells) % longitudeCells
        return y * longitudeCells + wrapped
    }

    private func nearby(_ viewport: RouteViewport) -> [Int] {
        guard !segments.isEmpty else { return [] }
        // Projection is azimuthal equidistant. Enclose the entire card in
        // a spherical cap centered at the vehicle.
        let angle = hypot(400, 259) * viewport.metersPerPixel / Self.radius
        guard angle.isFinite, angle < .pi / 2 else { return boundedScan() }
        let degrees = 180 / Double.pi
        let lat = viewport.center.latitude
        let y0 = Self.latitudeCell(lat - angle * degrees)
        let y1 = Self.latitudeCell(lat + angle * degrees)
        let latRad = lat / degrees
        guard abs(latRad) + angle < .pi / 2 else { return boundedScan() }
        let lonSpan = asin(min(1, sin(angle) / cos(latRad))) * degrees
        let x0 = Self.rawLongitudeCell(viewport.center.longitude - lonSpan)
        let x1 = Self.rawLongitudeCell(viewport.center.longitude + lonSpan)
        // Bound both cell enumeration and repeated references to the same
        // segment. Dense cells can otherwise consume substantial frame time
        // before any projection or clipping takes place.
        guard (y1 - y0 + 1) * (x1 - x0 + 1) <= Self.maxQueryCells else {
            return boundedScan()
        }
        var found = Set<Int>()
        var visited = 0
        for y in y0...y1 {
            for x in x0...x1 {
                if let entries = grid[Self.key(y, x)] {
                    guard entries.count <= Self.maxQueryReferences - visited else { return [] }
                    visited += entries.count
                    found.formUnion(entries)
                    guard found.count <= Self.maxCandidates else { return [] }
                }
            }
        }
        return found.sorted()
    }

    private func boundedScan() -> [Int] {
        segments.count <= Self.maxCandidates ? Array(segments.indices) : []
    }

    /// Liang–Barsky clipping against the full card.
    private static func clip(_ a: CGPoint, _ b: CGPoint) -> (CGPoint, CGPoint)? {
        let dx = b.x - a.x
        let dy = b.y - a.y
        guard a.x.isFinite, a.y.isFinite, dx.isFinite, dy.isFinite else { return nil }
        var low: CGFloat = 0
        var high: CGFloat = 1
        for (p, q) in [(-dx, a.x), (dx, 800 - a.x), (-dy, a.y), (dy, 400 - a.y)] {
            if p == 0 {
                if q < 0 { return nil }
            } else {
                let t = q / p
                if p < 0 { low = max(low, t) } else { high = min(high, t) }
                if low > high { return nil }
            }
        }
        return (CGPoint(x: a.x + low * dx, y: a.y + low * dy),
                CGPoint(x: a.x + high * dx, y: a.y + high * dy))
    }
}
