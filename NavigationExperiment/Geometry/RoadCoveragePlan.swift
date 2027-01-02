import Foundation
import NavPlanning

/// Plans a bounded set of offline road cells along the supplied route.
public enum RoadCoveragePlan {
    // Grid indices whose complete cells lie inside the contiguous-US bounding box.
    private static let xs = -6250 ... -3346
    private static let ys = 1220 ... 2469
    private static let maximumCells = 64
    private static let maximumSamples = 8192
    private static let maximumSegments = 8192
    private static let metersPerDegree = 111_320.0
    // Extra 50 m covers the distance to the nearest sample between vertices.
    private static let padding = 350.0
    private static let spacing = 100.0

    private struct Point {
        let lon: Double
        let lat: Double
    }

    /// Returns cells in encounter order, starting with the cell containing the
    /// earliest in-bounds point. Nearby cells within the padded corridor follow.
    /// The same method applies to replacement routes. Nonpositive limits return
    /// an empty result; positive limits are capped at 64 cells.
    public static func cells(for route: RouteModel, limit: Int = 8) -> [RoadCell] {
        let capacity = min(limit, maximumCells)
        guard capacity > 0, route.coordinates.count >= 2 else { return [] }
        var result: [RoadCell] = []
        var seen: Set<RoadCell> = []
        var samples = 0

        func add(_ point: Point) {
            let x = Int(floor(point.lon * 50))
            let y = Int(floor(point.lat * 50))
            guard xs.contains(x), ys.contains(y) else { return }
            let primary = RoadCell(x: x, y: y)
            if seen.insert(primary).inserted { result.append(primary) }
            guard result.count < capacity else { return }

            let latPad = padding / metersPerDegree
            let lonPad = latPad / cos(point.lat * .pi / 180)
            let minX = max(xs.lowerBound, Int(floor((point.lon - lonPad) * 50)))
            let maxX = min(xs.upperBound, Int(floor((point.lon + lonPad) * 50)))
            let minY = max(ys.lowerBound, Int(floor((point.lat - latPad) * 50)))
            let maxY = min(ys.upperBound, Int(floor((point.lat + latPad) * 50)))
            guard minX <= maxX, minY <= maxY else { return }
            // Sort by distance to the cell rectangle, then by grid index.
            // This makes ties stable and favors the nearest boundary first.
            var neighbors: [(RoadCell, Double)] = []
            for nx in minX...maxX {
                for ny in minY...maxY where nx != x || ny != y {
                    let cell = RoadCell(x: nx, y: ny)
                    let dx = max(0, max(cell.west - point.lon, point.lon - cell.east))
                        * metersPerDegree * cos(point.lat * .pi / 180)
                    let dy = max(0, max(cell.south - point.lat, point.lat - cell.north)) * metersPerDegree
                    let squaredDistance = dx * dx + dy * dy
                    if squaredDistance <= padding * padding {
                        neighbors.append((cell, squaredDistance))
                    }
                }
            }
            neighbors.sort {
                if $0.1 != $1.1 { return $0.1 < $1.1 }
                if $0.0.x != $1.0.x { return $0.0.x < $1.0.x }
                return $0.0.y < $1.0.y
            }
            for (cell, _) in neighbors {
                if result.count >= capacity { break }
                if seen.insert(cell).inserted { result.append(cell) }
            }
        }

        for index in 0..<min(route.coordinates.count - 1, maximumSegments) {
            if result.count >= capacity || samples >= maximumSamples { break }
            let a = route.coordinates[index]
            let b = route.coordinates[index + 1]
            guard a != b, abs(b.longitude - a.longitude) <= 180 else { continue }
            guard let (start, end) = clipped(Point(lon: a.longitude, lat: a.latitude),
                                              Point(lon: b.longitude, lat: b.latitude)) else { continue }
            // A conservative degree-to-meter conversion keeps samples close
            // together even at the southern edge of the bounding box.
            let span = max(abs(end.lon - start.lon), abs(end.lat - start.lat)) * metersPerDegree * 1.415
            let count = max(1, Int(ceil(span / spacing)))
            for step in 0...count {
                if result.count >= capacity || samples >= maximumSamples { break }
                let t = Double(step) / Double(count)
                add(Point(lon: start.lon + (end.lon - start.lon) * t,
                          lat: start.lat + (end.lat - start.lat) * t))
                samples += 1
            }
        }
        if result.isEmpty, let first = route.coordinates.first {
            let point = Point(lon: first.longitude, lat: first.latitude)
            if clipped(point, point) != nil { add(point) }
        }
        return result
    }

    /// Clip before sampling so a long segment entering the box can contribute
    /// without walking through out-of-bounds coordinates.
    private static func clipped(_ a: Point, _ b: Point) -> (Point, Point)? {
        let west = Double(xs.lowerBound) / 50
        let east = Double(xs.upperBound + 1) / 50 - 1e-10
        let south = Double(ys.lowerBound) / 50
        let north = Double(ys.upperBound + 1) / 50 - 1e-10
        var low = 0.0
        var high = 1.0
        func clip(_ origin: Double, _ delta: Double, _ minimum: Double, _ maximum: Double) -> Bool {
            if delta == 0 { return origin >= minimum && origin <= maximum }
            let first = (minimum - origin) / delta
            let last = (maximum - origin) / delta
            low = max(low, min(first, last))
            high = min(high, max(first, last))
            return low <= high
        }
        let dx = b.lon - a.lon
        let dy = b.lat - a.lat
        guard clip(a.lon, dx, west, east), clip(a.lat, dy, south, north) else { return nil }
        func point(_ t: Double) -> Point {
            Point(lon: min(east, max(west, a.lon + t * dx)),
                  lat: min(north, max(south, a.lat + t * dy)))
        }
        return (point(low), point(high))
    }
}
