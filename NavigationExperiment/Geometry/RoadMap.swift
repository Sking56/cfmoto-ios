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

    private struct Polygon: Sendable {
        let rings: [[RouteCoordinate]]
        let kind: AreaKind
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
    private let polygons: [Polygon]
    private let areaGrid: [Int: [Int]]
    private let vectorGrids: [RoadKind: [Int: [Int]]]
    private let vectorIndices: [RoadKind: [Int]]
    public let vectorAttribution: Bool

    /// Combines up to sixteen layers. Nested collections are flattened.
    public init(layers: [RoadMap]) {
        let flat = layers.prefix(16).flatMap { $0.layers.isEmpty ? [$0] : $0.layers }
        let selected = Array(flat.prefix(16))
        self.layers = selected
        vectorAttribution = selected.contains { $0.vectorAttribution }
        segments = []
        grid = [:]
        polygons = []
        areaGrid = [:]
        vectorGrids = [:]
        vectorIndices = [:]
    }

    private let segments: [Segment]
    private let grid: [Int: [Int]]

    /// Requires a FeatureCollection of LineString features. Each position
    /// contains longitude, latitude and optionally altitude. Unknown classes
    /// default to local. Names over 128 UTF-8 bytes are omitted. Invalid or
    /// entirely degenerate input rejects the layer.
    public init(geoJSON: Data) throws {
        try self.init(data: geoJSON, vector: false)
    }

    /// Vector imports additionally accept building, water and park polygons.
    public init(vectorGeoJSON: Data) throws {
        try self.init(data: vectorGeoJSON, vector: true)
    }

    private init(data geoJSON: Data, vector: Bool) throws {
        guard geoJSON.count <= Self.maxBytes,
              let root = try JSONSerialization.jsonObject(with: geoJSON) as? [String: Any],
              root["type"] as? String == "FeatureCollection",
              let features = root["features"] as? [[String: Any]],
              features.count <= Self.maxFeatures else { throw PlanningError.invalidInput }
        var segments: [Segment] = []
        var grid: [Int: [Int]] = [:]
        var polygons: [Polygon] = []
        var areaGrid: [Int: [Int]] = [:]
        var vectorGrids: [RoadKind: [Int: [Int]]] = [:]
        var vectorIndices: [RoadKind: [Int]] = [:]
        var positions = 0
        var references = 0
        for (featureIndex, feature) in features.enumerated() {
            guard feature["type"] as? String == "Feature",
                  let geometry = feature["geometry"] as? [String: Any],
                  let geometryType = geometry["type"] as? String else { throw PlanningError.invalidInput }
            let properties = feature["properties"] as? [String: Any] ?? [:]
            if vector && geometryType == "Polygon" {
                guard let kind = (properties["class"] as? String).flatMap(AreaKind.init(rawValue:)),
                      let rawRings = geometry["coordinates"] as? [[[NSNumber]]],
                      !rawRings.isEmpty, rawRings.count <= 64 else { throw PlanningError.invalidInput }
                var rings: [[RouteCoordinate]] = []
                var minLon = Double.infinity, maxLon = -Double.infinity
                var minLat = Double.infinity, maxLat = -Double.infinity
                for raw in rawRings {
                    guard raw.count >= 4, raw.count <= 4096,
                          raw.count <= Self.maxPositions - positions else { throw PlanningError.invalidInput }
                    positions += raw.count
                    var ring: [RouteCoordinate] = []
                    var unwrapped: Double?
                    for values in raw {
                        let point = try Self.coordinate(values)
                        let reference = unwrapped ?? (minLon.isFinite ? minLon : point.longitude)
                        let lon = reference + Self.longitudeDelta(reference, point.longitude)
                        unwrapped = lon
                        minLon = min(minLon, lon); maxLon = max(maxLon, lon)
                        minLat = min(minLat, point.latitude); maxLat = max(maxLat, point.latitude)
                        ring.append(point)
                    }
                    guard ring.first == ring.last, Set(ring).count >= 3 else { throw PlanningError.invalidInput }
                    rings.append(ring)
                }
                guard maxLon - minLon <= 10, maxLat - minLat <= 10 else { throw PlanningError.invalidInput }
                let x0 = Self.rawLongitudeCell(minLon), x1 = Self.rawLongitudeCell(maxLon)
                let y0 = Self.latitudeCell(minLat), y1 = Self.latitudeCell(maxLat)
                let needed = (x1 - x0 + 1) * (y1 - y0 + 1)
                guard needed <= Self.maxReferences - references else { throw PlanningError.invalidInput }
                references += needed
                let index = polygons.count
                polygons.append(Polygon(rings: rings, kind: kind))
                for y in y0...y1 {
                    for x in x0...x1 { areaGrid[Self.key(y, x), default: []].append(index) }
                }
                continue
            }
            guard geometryType == "LineString",
                  let coordinates = geometry["coordinates"] as? [[NSNumber]],
                  coordinates.count >= 2, coordinates.count <= Self.maxPositions - positions else {
                throw PlanningError.invalidInput
            }
            positions += coordinates.count
            let rawName = properties["name"] as? String
            let name = rawName.flatMap { $0.utf8.count <= Self.maxNameBytes ? $0 : nil }
            let kind = (properties["class"] as? String).flatMap(RoadKind.init(rawValue:)) ?? .local
            var previous: RouteCoordinate?
            for values in coordinates {
                let point = try Self.coordinate(values)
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
                    if vector { vectorIndices[kind, default: []].append(index) }
                    let y0 = Self.latitudeCell(min(a.latitude, point.latitude))
                    let y1 = Self.latitudeCell(max(a.latitude, point.latitude))
                    let x0 = Self.rawLongitudeCell(min(a.longitude, a.longitude + delta))
                    let x1 = Self.rawLongitudeCell(max(a.longitude, a.longitude + delta))
                    let needed = (y1 - y0 + 1) * (x1 - x0 + 1)
                    guard needed <= Self.maxReferences - references else { throw PlanningError.invalidInput }
                    references += needed
                    for y in y0...y1 {
                        for x in x0...x1 {
                            let key = Self.key(y, x)
                            if vector {
                                vectorGrids[kind, default: [:]][key, default: []].append(index)
                            } else {
                                grid[key, default: []].append(index)
                            }
                        }
                    }
                }
                previous = point
            }
        }
        guard !segments.isEmpty || (vector && !polygons.isEmpty) else { throw PlanningError.invalidInput }
        layers = []
        self.segments = segments
        self.grid = grid
        self.polygons = polygons
        self.areaGrid = areaGrid
        self.vectorGrids = vectorGrids
        self.vectorIndices = vectorIndices
        vectorAttribution = vector
    }

    private static func coordinate(_ values: [NSNumber]) throws -> RouteCoordinate {
        guard (2...3).contains(values.count),
              values.allSatisfy({ CFGetTypeID($0) != CFBooleanGetTypeID() && $0.doubleValue.isFinite })
        else { throw PlanningError.invalidInput }
        return try RouteCoordinate(latitude: values[1].doubleValue, longitude: values[0].doubleValue)
    }

    /// Returns clipped, contiguous runs in the 800 × 400 pixel card space.
    /// Returns an empty layer if the query or visible segment budget is exceeded.
    public func visible(in viewport: RouteViewport) -> [ProjectedRoad] {
        if vectorAttribution {
            return prioritizedRoads(in: viewport)
        }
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

    /// Vector views spend their segment budget on major roads first. Manual
    /// imports retain their original all-or-empty behavior in visible(in:).
    private func prioritizedRoads(in viewport: RouteViewport) -> [ProjectedRoad] {
        if !layers.isEmpty {
            // Each child query is bounded. Merge by class before applying the
            // shared budget, including manual layers in a mixed map.
            let children = layers.map { $0.visible(in: viewport) }
            var result: [ProjectedRoad] = []
            var remaining = Self.maxVisibleSegments
            for kind in [RoadKind.major, .local, .minor] {
                for roads in children {
                    for road in roads where road.kind == kind {
                        guard remaining > 0 else { return result }
                        let count = min(remaining, road.points.count - 1)
                        guard count > 0 else { continue }
                        result.append(ProjectedRoad(points: Array(road.points.prefix(count + 1)),
                                                    name: road.name, kind: road.kind))
                        remaining -= count
                    }
                }
            }
            return result
        }
        var result: [ProjectedRoad] = []
        var remaining = Self.maxVisibleSegments
        for kind in [RoadKind.major, .local, .minor] {
            guard remaining > 0 else { break }
            let candidates = nearby(viewport, roadKind: kind)
            var points: [CGPoint] = []
            var previousIndex: Int?
            var feature: Int?
            func flush() {
                if points.count >= 2, let previousIndex {
                    result.append(ProjectedRoad(points: points, name: segments[previousIndex].name, kind: kind))
                }
                points.removeAll(keepingCapacity: true)
                previousIndex = nil
                feature = nil
            }
            for index in candidates {
                guard remaining > 0 else { break }
                let segment = segments[index]
                guard segment.kind == kind else { continue }
                guard let (start, end) = Self.clip(viewport.project(segment.a), viewport.project(segment.b)) else {
                    flush()
                    continue
                }
                remaining -= 1
                if let previousIndex, index == previousIndex + 1, feature == segment.feature,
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
        }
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

    private func nearby(_ viewport: RouteViewport, area: Bool = false, roadKind: RoadKind? = nil) -> [Int] {
        let indexGrid = roadKind.map { vectorGrids[$0] ?? [:] } ?? (area ? areaGrid : grid)
        let count = area ? polygons.count : segments.count
        guard count > 0 else { return [] }
        func fallback() -> [Int] {
            if let roadKind {
                return Array((vectorIndices[roadKind] ?? []).prefix(Self.maxCandidates))
            }
            return boundedScan(count: count)
        }
        // Projection is azimuthal equidistant. Enclose the entire card in
        // a spherical cap centered at the vehicle.
        let angle = hypot(400, 259) * viewport.metersPerPixel / Self.radius
        guard angle.isFinite, angle < .pi / 2 else { return fallback() }
        let degrees = 180 / Double.pi
        let lat = viewport.center.latitude
        let y0 = Self.latitudeCell(lat - angle * degrees)
        let y1 = Self.latitudeCell(lat + angle * degrees)
        let latRad = lat / degrees
        guard abs(latRad) + angle < .pi / 2 else { return fallback() }
        let lonSpan = asin(min(1, sin(angle) / cos(latRad))) * degrees
        let x0 = Self.rawLongitudeCell(viewport.center.longitude - lonSpan)
        let x1 = Self.rawLongitudeCell(viewport.center.longitude + lonSpan)
        // Bound both cell enumeration and repeated references to the same
        // segment. Dense cells can otherwise consume substantial frame time
        // before any projection or clipping takes place.
        guard (y1 - y0 + 1) * (x1 - x0 + 1) <= Self.maxQueryCells else {
            return fallback()
        }
        var found = Set<Int>()
        var visited = 0
        for y in y0...y1 {
            for x in x0...x1 {
                if let entries = indexGrid[Self.key(y, x)] {
                    let allowance = Self.maxQueryReferences - visited
                    if roadKind != nil {
                        // A dense class must not erase the whole vector layer.
                        // Stop at the work budget and retain the candidates found.
                        let take = min(entries.count, allowance)
                        found.formUnion(entries.prefix(take))
                        visited += take
                        if take < entries.count || visited >= Self.maxQueryReferences || found.count >= Self.maxCandidates {
                            return Array(found.sorted().prefix(Self.maxCandidates))
                        }
                    } else {
                        guard entries.count <= allowance else { return [] }
                        visited += entries.count
                        found.formUnion(entries)
                        guard found.count <= Self.maxCandidates else { return [] }
                    }
                }
            }
        }
        return found.sorted()
    }

    private func boundedScan(count: Int) -> [Int] {
        count <= Self.maxCandidates ? Array(0..<count) : []
    }

    /// Projects only indexed polygons touching the viewport. Drawing clips rings
    /// to the map rectangle and uses even-odd filling to preserve holes.
    public func areas(in viewport: RouteViewport, fullScreen: Bool = false) -> [ProjectedArea] {
        if !layers.isEmpty {
            var result: [ProjectedArea] = []
            var vertices = 0
            for layer in layers {
                let areas = layer.areas(in: viewport, fullScreen: fullScreen)
                for area in areas {
                    vertices += area.rings.reduce(0) { $0 + $1.count }
                    guard result.count < 500, vertices <= 12_000 else { return [] }
                    result.append(area)
                }
            }
            return result
        }
        var result: [ProjectedArea] = []
        var vertices = 0
        var examined = 0
        let bounds = fullScreen ? CGRect(x: 0, y: 0, width: 800, height: 400) : CGRect(x: 0, y: 84, width: 800, height: 258)
        for index in nearby(viewport, area: true) {
            let polygon = polygons[index]
            examined += polygon.rings.reduce(0) { $0 + $1.count }
            guard examined <= 24_000 else { return [] }
            let rings = polygon.rings.map { $0.map(viewport.project) }
            var minX = CGFloat.infinity, minY = CGFloat.infinity
            var maxX = -CGFloat.infinity, maxY = -CGFloat.infinity
            for ring in rings {
                for point in ring {
                    guard point.x.isFinite, point.y.isFinite else { return [] }
                    minX = min(minX, point.x); maxX = max(maxX, point.x)
                    minY = min(minY, point.y); maxY = max(maxY, point.y)
                }
            }
            let box = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            guard box.intersects(bounds) else { continue }
            vertices += rings.reduce(0) { $0 + $1.count }
            guard result.count < 500, vertices <= 12_000 else { return [] }
            result.append(ProjectedArea(rings: rings, kind: polygon.kind))
        }
        return result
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
