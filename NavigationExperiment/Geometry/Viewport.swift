import Foundation
import NavPlanning

/// Speed and distance are in SI units. Zoom is expressed in meters per pixel.
public struct ViewportFilter: Sendable {
    private var lastTime: Date?
    private var zoom: Double?
    private var target: Double?
    private var lastSpeed: Double = 0

    public init() {}

    public mutating func update(speed: Double?, distanceToTurn: Double, time: Date) -> Double {
        if let lastTime, let zoom {
            let elapsed = time.timeIntervalSince(lastTime)
            guard elapsed.isFinite, elapsed > 0 else { return zoom }
        }
        if let speed, speed.isFinite, speed >= 0 { lastSpeed = speed }
        let speedFraction = min(lastSpeed / 36, 1)
        let cruise = 0.4 + 3.1 * pow(speedFraction, 0.85)

        // Smoothstep keeps the approach transition continuous at both ends.
        let distance = distanceToTurn.isFinite ? max(0, distanceToTurn) : 350
        let fraction = min(1, max(0, (distance - 30) / 320))
        let blend = fraction * fraction * (3 - 2 * fraction)
        let desired = min(cruise, 0.55) + max(0, cruise - 0.55) * blend

        guard let previous = zoom, let lastTime else {
            zoom = desired
            target = desired
            self.lastTime = time
            return desired
        }
        let elapsed = time.timeIntervalSince(lastTime)
        guard elapsed.isFinite, elapsed > 0 else { return previous }
        self.lastTime = time

        // Ignore small changes in the target, then ease toward it at a time-based rate.
        if let target {
            if abs(desired - target) >= 0.08 { self.target = desired }
        } else {
            self.target = desired
        }
        let goal = self.target ?? desired
        let timeConstant = goal < previous ? 1.35 : 3.5
        let alpha = 1 - exp(-min(elapsed, 10) / timeConstant)
        let result = min(3.5, max(0.4, previous + (goal - previous) * alpha))
        zoom = result
        return result
    }
}

/// Local heading-up projection into the navigation card's top-left pixel space.
public struct RouteViewport: Equatable, Sendable {
    public let center: RouteCoordinate
    public let heading: Double
    public let metersPerPixel: Double

    public init(center: RouteCoordinate, heading: Double, metersPerPixel: Double) {
        self.center = center
        let normalized = heading.isFinite ? heading.truncatingRemainder(dividingBy: 360) : 0
        self.heading = normalized < 0 ? normalized + 360 : normalized
        self.metersPerPixel = metersPerPixel.isFinite && metersPerPixel > 0 ? metersPerPixel : 1
    }

    public func project(_ coordinate: RouteCoordinate) -> CGPoint {
        let radians = Double.pi / 180
        let lat1 = center.latitude * radians
        let lat2 = coordinate.latitude * radians
        let deltaLat = lat2 - lat1
        let deltaLon = ((coordinate.longitude - center.longitude) * radians)
            .truncatingRemainder(dividingBy: 2 * .pi)
        let lon = atan2(sin(deltaLon), cos(deltaLon))
        let a = pow(sin(deltaLat / 2), 2) + cos(lat1) * cos(lat2) * pow(sin(lon / 2), 2)
        let distance = 6_371_008.8 * 2 * atan2(sqrt(max(0, min(1, a))), sqrt(max(0, 1 - a)))
        // Great-circle initial bearing remains stable near the poles and date line.
        let bearing = atan2(sin(lon) * cos(lat2),
                            cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(lon))
        let relative = bearing - heading * radians
        let right = distance * sin(relative) / metersPerPixel
        let forward = distance * cos(relative) / metersPerPixel
        return CGPoint(x: 400 + right, y: 259 - forward)
    }
}
