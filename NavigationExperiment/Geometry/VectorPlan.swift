import Foundation
import NavPlanning

/// Fixed-zoom XYZ tiles in route encounter order, with a small corridor around the route.
enum VectorPlan {
    private static let side = 1 << 14
    private static let latitudeLimit = 85.0511287798066
    private static let maximumSamples = 8192
    private static let maximumSegments = 8192
    private static let paddingMeters = 350.0
    private static let circumference = 40_075_016.686

    static func tiles(for route: RouteModel, expanded: Bool = false) -> (tiles: [VectorTile], limited: Bool) {
        let limit = expanded ? 32 : 8
        guard route.coordinates.count >= 2 else { return ([], false) }
        var result: [VectorTile] = []
        var seen = Set<VectorTile>()
        var samples = 0
        var limited = false

        func project(_ point: RouteCoordinate) -> (Double, Double) {
            let lat = min(latitudeLimit, max(-latitudeLimit, point.latitude)) * .pi / 180
            return ((point.longitude + 180) / 360 * Double(side),
                    (1 - asinh(tan(lat)) / .pi) / 2 * Double(side))
        }

        func add(_ x: Int, _ y: Int) {
            guard (0..<side).contains(y) else { return }
            let wrapped = ((x % side) + side) % side
            let tile = VectorTile(x: wrapped, y: y)
            guard seen.insert(tile).inserted else { return }
            if result.count == limit { limited = true; return }
            result.append(tile)
        }

        func sample(_ x: Double, _ y: Double) {
            let ix = Int(floor(x))
            let iy = min(side - 1, max(0, Int(floor(y))))
            add(ix, iy)
            let latitude = atan(sinh(.pi * (1 - 2 * y / Double(side))))
            let pad = paddingMeters * Double(side) / (circumference * cos(latitude))
            let minX = Int(floor(x - pad)), maxX = Int(floor(x + pad))
            let minY = max(0, Int(floor(y - pad))), maxY = min(side - 1, Int(floor(y + pad)))
            guard minY <= maxY else { return }
            var neighbors: [(Int, Int, Double)] = []
            for nx in minX...maxX {
                for ny in minY...maxY where nx != ix || ny != iy {
                    let dx = max(0, max(Double(nx) - x, x - Double(nx + 1)))
                    let dy = max(0, max(Double(ny) - y, y - Double(ny + 1)))
                    let distance = dx * dx + dy * dy
                    if distance <= pad * pad { neighbors.append((nx, ny, distance)) }
                }
            }
            neighbors.sort {
                if $0.2 != $1.2 { return $0.2 < $1.2 }
                if $0.0 != $1.0 { return $0.0 < $1.0 }
                return $0.1 < $1.1
            }
            for (nx, ny, _) in neighbors { add(nx, ny) }
        }

        let segments = min(route.coordinates.count - 1, maximumSegments)
        for i in 0..<segments {
            let a = project(route.coordinates[i])
            let b = project(route.coordinates[i + 1])
            var dx = b.0 - a.0
            if dx > Double(side) / 2 { dx -= Double(side) }
            if dx < -Double(side) / 2 { dx += Double(side) }
            let dy = b.1 - a.1
            let steps = max(1, Int(ceil(max(abs(dx), abs(dy)) * 4)))
            for step in 0...steps {
                guard samples < maximumSamples, !limited else { return (result, true) }
                let t = Double(step) / Double(steps)
                sample(a.0 + t * dx, a.1 + t * dy)
                samples += 1
            }
        }
        if route.coordinates.count - 1 > segments { limited = true }
        return (result, limited)
    }
}
