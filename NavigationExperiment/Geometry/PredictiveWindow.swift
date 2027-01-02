import Foundation
import NavPlanning

/// A center-first z14 window with a bounded forward lookahead.
public enum PredictiveWindow {
    private static let radius = 6_371_000.0
    private static let radians = Double.pi / 180
    private static let maximumLookahead = 2_500.0
    private static let forwardSamples = 32

    public static func tiles(near coordinate: RouteCoordinate, speed: Double?, course: Double,
                             route: RouteGeometry?) -> [VectorTile] {
        guard let center = VectorTile(coordinate: coordinate) else { return [] }
        let neighbors = center.neighbors
        guard let speed, speed.isFinite, (1...70).contains(speed), course.isFinite, (0...360).contains(course) else {
            return neighbors
        }
        let heading = normalized(course)
        let distance = min(maximumLookahead, speed * 45)
        var routeOffset: Double?
        if let route {
            routeOffset = matchingOffset(on: route, near: coordinate, heading: heading, speed: speed)
        }

        var forward: [VectorTile] = []
        var seen = Set<VectorTile>()
        for step in 1...forwardSamples {
            let travel = distance * Double(step) / Double(forwardSamples)
            let point: RouteCoordinate?
            if let route, let offset = routeOffset {
                point = route.coordinate(at: min(route.length, offset + travel))
            } else {
                point = destination(from: coordinate, bearing: heading, distance: travel)
            }
            if let point, let tile = VectorTile(coordinate: point), seen.insert(tile).inserted {
                forward.append(tile)
            }
        }

        // Keep every immediate neighbor, prioritizing those on the forward
        // path. At most four additional tiles can be selected beyond them.
        let nearby = Set(neighbors)
        var result = [center]
        var included: Set<VectorTile> = [center]
        for tile in forward where nearby.contains(tile) && included.insert(tile).inserted {
            result.append(tile)
        }
        for tile in neighbors where included.insert(tile).inserted { result.append(tile) }
        for tile in forward where included.insert(tile).inserted {
            guard result.count < 13 else { break }
            result.append(tile)
        }
        return result
    }

    /// Search a fixed number of distance samples, then refine the best
    /// interval. RouteGeometry's distance index keeps each lookup logarithmic.
    private static func matchingOffset(on route: RouteGeometry, near point: RouteCoordinate,
                                       heading: Double, speed: Double) -> Double? {
        guard route.length.isFinite, route.length > 0 else { return nil }
        let divisions = 256
        let spacing = route.length / Double(divisions)
        func score(_ offset: Double) -> Double {
            let separation = distance(point, route.coordinate(at: offset))
            let angle = angularDifference(heading, route.bearing(at: offset))
            return separation + angle * 0.3
        }
        var best = 0.0
        var bestScore = score(best)
        for index in 1...divisions {
            let offset = Double(index) * spacing
            let candidate = score(offset)
            if candidate < bestScore {
                best = offset
                bestScore = candidate
            }
        }
        var low = max(0, best - spacing)
        var high = min(route.length, best + spacing)
        for _ in 0..<16 {
            let left = low + (high - low) / 3
            let right = high - (high - low) / 3
            if score(left) <= score(right) { high = right } else { low = left }
        }
        let refined = (low + high) / 2
        if score(refined) < bestScore { best = refined }
        guard distance(point, route.coordinate(at: best)) <= min(150, max(75, speed * 5)),
              angularDifference(heading, route.bearing(at: best)) <= 65 else { return nil }
        return best
    }

    private static func normalized(_ degrees: Double) -> Double {
        let n = degrees.truncatingRemainder(dividingBy: 360)
        return n < 0 ? n + 360 : n
    }

    private static func angularDifference(_ a: Double, _ b: Double) -> Double {
        let difference = abs(normalized(a) - normalized(b))
        return min(difference, 360 - difference)
    }

    private static func distance(_ a: RouteCoordinate, _ b: RouteCoordinate) -> Double {
        let lat = (b.latitude - a.latitude) * radians
        let lon = (b.longitude - a.longitude) * radians
        let h = pow(sin(lat / 2), 2)
            + cos(a.latitude * radians) * cos(b.latitude * radians) * pow(sin(lon / 2), 2)
        return 2 * radius * asin(sqrt(min(1, max(0, h))))
    }

    private static func destination(from point: RouteCoordinate, bearing: Double,
                                    distance: Double) -> RouteCoordinate? {
        let lat = point.latitude * radians
        let direction = bearing * radians
        let arc = distance / radius
        let targetLat = asin(min(1, max(-1, sin(lat) * cos(arc) + cos(lat) * sin(arc) * cos(direction))))
        let delta = atan2(sin(direction) * sin(arc) * cos(lat), cos(arc) - sin(lat) * sin(targetLat))
        var lon = point.longitude + delta / radians
        if lon > 180 { lon -= 360 }
        if lon < -180 { lon += 360 }
        return try? RouteCoordinate(latitude: targetLat / radians, longitude: lon)
    }
}
