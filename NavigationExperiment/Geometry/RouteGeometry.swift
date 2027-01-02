import Foundation
import NavPlanning

/// Distance-indexed spherical polyline. Bearings are clockwise from true north.
public struct RouteGeometry: Sendable {
    public let length: Double
    private let points: [RouteCoordinate]
    private let offsets: [Double]
    private static let radius = 6_371_000.0
    private static let radians = Double.pi / 180

    public init(route: RouteModel) throws {
        guard let first = route.coordinates.first else { throw PlanningError.invalidInput }
        var points = [first]
        var offsets = [0.0]
        for point in route.coordinates.dropFirst() {
            let arc = Self.arc(points[points.count - 1], point)
            guard arc.isFinite, arc < .pi - 1e-8 else { throw PlanningError.invalidInput }
            let distance = arc * Self.radius
            if distance <= 0.000001 { continue }
            let next = offsets[offsets.count - 1] + distance
            guard next.isFinite, next > offsets[offsets.count - 1] else {
                throw PlanningError.invalidInput
            }
            points.append(point)
            offsets.append(next)
        }
        guard points.count >= 2, let length = offsets.last, length > 0 else {
            throw PlanningError.invalidInput
        }
        self.points = points
        self.offsets = offsets
        self.length = length
    }

    public func coordinate(at distance: Double) -> RouteCoordinate {
        let d = clamped(distance)
        if d <= 0 { return points[0] }
        if d >= length { return points[points.count - 1] }
        let i = segment(at: d)
        let fraction = (d - offsets[i]) / (offsets[i + 1] - offsets[i])
        return Self.interpolate(points[i], points[i + 1], fraction: fraction)
    }

    public func bearing(at distance: Double) -> Double {
        let d = clamped(distance)
        let i = segment(at: d)
        if d >= length {
            return Self.normalized(Self.initialBearing(points[i + 1], points[i]) + 180)
        }
        return Self.initialBearing(coordinate(at: d), points[i + 1])
    }

    public func section(from start: Double, to end: Double) -> [RouteCoordinate] {
        let a = clamped(start)
        let b = clamped(end)
        if a == b { return [coordinate(at: a)] }
        let low = min(a, b)
        let high = max(a, b)
        var result = [coordinate(at: low)]
        var i = segment(at: low) + 1
        while i < offsets.count && offsets[i] < high {
            result.append(points[i])
            i += 1
        }
        result.append(coordinate(at: high))
        return a < b ? result : Array(result.reversed())
    }

    private func clamped(_ distance: Double) -> Double {
        distance.isNaN ? 0 : min(length, max(0, distance))
    }

    private func segment(at distance: Double) -> Int {
        var low = 0
        var high = offsets.count - 1
        while low + 1 < high {
            let mid = low + (high - low) / 2
            if offsets[mid] <= distance { low = mid } else { high = mid }
        }
        return low
    }

    private static func normalized(_ degrees: Double) -> Double {
        let value = degrees.truncatingRemainder(dividingBy: 360)
        return value < 0 ? value + 360 : value
    }

    private static func longitudeDelta(_ a: Double, _ b: Double) -> Double {
        var d = b - a
        if d > 180 { d -= 360 }
        if d < -180 { d += 360 }
        return d * radians
    }

    private static func arc(_ a: RouteCoordinate, _ b: RouteCoordinate) -> Double {
        let lat = (b.latitude - a.latitude) * radians
        let lon = longitudeDelta(a.longitude, b.longitude)
        let h = pow(sin(lat / 2), 2)
            + cos(a.latitude * radians) * cos(b.latitude * radians) * pow(sin(lon / 2), 2)
        return 2 * asin(sqrt(min(1, max(0, h))))
    }

    private static func initialBearing(_ a: RouteCoordinate, _ b: RouteCoordinate) -> Double {
        let lat1 = a.latitude * radians
        let lat2 = b.latitude * radians
        let lon = longitudeDelta(a.longitude, b.longitude)
        let y = sin(lon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(lon)
        return normalized(atan2(y, x) / radians)
    }

    private static func interpolate(_ a: RouteCoordinate, _ b: RouteCoordinate,
                                    fraction: Double) -> RouteCoordinate {
        if fraction <= 0 { return a }
        if fraction >= 1 { return b }
        let angle = arc(a, b)
        let bearing = initialBearing(a, b) * radians
        let lat = a.latitude * radians
        let travel = angle * fraction
        let targetLat = asin(min(1, max(-1, sin(lat) * cos(travel)
            + cos(lat) * sin(travel) * cos(bearing))))
        let delta = atan2(sin(bearing) * sin(travel) * cos(lat),
                          cos(travel) - sin(lat) * sin(targetLat))
        var lon = a.longitude + delta / radians
        if lon > 180 { lon -= 360 }
        if lon < -180 { lon += 360 }
        return (try? RouteCoordinate(latitude: targetLat / radians, longitude: lon)) ?? a
    }
}
