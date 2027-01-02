import Foundation

/// Filters GPS course in degrees clockwise from north. Speed is in meters per second.
public struct HeadingFilter: Sendable {
    private var heading: Double?
    private var lastTime: Date?
    private var moving = false

    public init() {}

    public mutating func update(course: Double?, speed: Double?, routeBearing: Double, time: Date) -> Double {
        guard time.timeIntervalSinceReferenceDate.isFinite,
              lastTime.map({ time > $0 }) ?? true else {
            return heading ?? Self.normalized(routeBearing) ?? 0
        }

        let previousTime = lastTime
        lastTime = time
        // Separate thresholds keep small GPS speed fluctuations from toggling movement.
        if let speed, speed.isFinite, speed >= 0 {
            moving = moving ? speed > 0.7 : speed >= 1.5
        } else {
            moving = false
        }

        let route = Self.normalized(routeBearing)
        // GPS course is unreliable at walking pauses and while stationary.
        let gps = course.flatMap { value -> Double? in
            guard value >= 0, value < 360 else { return nil }
            return Self.normalized(value)
        }
        guard let current = heading else {
            let initial = (moving ? gps : nil) ?? route ?? 0
            heading = initial
            return initial
        }
        guard moving, let target = gps ?? route else { return current }

        let elapsed = min(2, max(0, time.timeIntervalSince(previousTime ?? time)))
        // Smooth across north and limit rotation even after a long gap.
        var delta = (target - current).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta <= -180 { delta += 360 }
        let smoothed = delta * (1 - exp(-elapsed / 0.45))
        let limit = 90 * elapsed
        let change = min(limit, max(-limit, smoothed))
        let next = Self.normalized(current + change) ?? current
        heading = next
        return next
    }

    private static func normalized(_ value: Double) -> Double? {
        guard value.isFinite else { return nil }
        let remainder = value.truncatingRemainder(dividingBy: 360)
        return remainder < 0 ? remainder + 360 : remainder
    }
}
