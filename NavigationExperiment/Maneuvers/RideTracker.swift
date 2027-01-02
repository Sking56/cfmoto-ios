import Foundation
import NavPlanning

/// Matches foreground fixes to a route polyline. Distances are in meters.
public struct RideTracker: Sendable {
    private struct Segment: Sendable {
        let start: RouteCoordinate
        let end: RouteCoordinate
        let offset: Double
        let length: Double
    }

    private struct Match {
        let along: Double
        let lateral: Double
    }

    private let route: RouteModel
    private let segments: [Segment]
    private let length: Double
    private let maneuverOffsets: [Double]
    private var lastSeen: Date?
    private var lastMatched: Date?
    private var position: Double?
    private var furthest = 0.0
    private var arrived = false

    public init(route: RouteModel) throws {
        var segments: [Segment] = []
        var length = 0.0
        for (a, b) in zip(route.coordinates, route.coordinates.dropFirst()) {
            let distance = Self.distance(a, b)
            if distance > 0.001 {
                segments.append(Segment(start: a, end: b, offset: length, length: distance))
                length += distance
            }
        }
        guard length.isFinite, length > 0, !segments.isEmpty else {
            throw PlanningError.invalidInput
        }
        self.route = route
        self.segments = segments
        self.length = length

        // Instructions apply at the beginning of each step. Scale step distances
        // to the polyline length to accommodate rounding in directions responses.
        let stepLength = route.steps.reduce(0) { $0 + $1.distance }
        guard stepLength.isFinite else { throw PlanningError.invalidInput }
        var offsets: [Double] = []
        var distance = 0.0
        for (index, step) in route.steps.enumerated() {
            if stepLength > 0 {
                offsets.append(min(length, distance / stepLength * length))
            } else if let start = step.coordinates.first {
                let matches = segments.map { Self.project(start, onto: $0) }
                offsets.append(matches.min(by: { $0.lateral < $1.lateral })?.along ?? 0)
            } else {
                offsets.append(route.steps.count > 1 && index == route.steps.count - 1 ? length : 0)
            }
            distance += step.distance
        }
        // A later instruction cannot precede an earlier one.
        for index in offsets.indices.dropFirst() {
            offsets[index] = max(offsets[index - 1], offsets[index])
        }
        maneuverOffsets = offsets
    }

    // Use the same scaled polyline offsets as the current maneuver. Never
    // skip an unclassified instruction to suggest a later turn.
    func following(after index: Int) -> (maneuver: Maneuver, gap: Double)? {
        guard maneuverOffsets.indices.contains(index), maneuverOffsets.indices.contains(index + 1) else { return nil }
        let gap = maneuverOffsets[index + 1] - maneuverOffsets[index]
        guard gap > 0, gap <= 500 else { return nil }
        let maneuver = ManeuverClassifier.classify(route.steps[index + 1])
        switch maneuver.kind {
        case .arrive, .straight, .unknown: return nil
        default: return (maneuver, gap)
        }
    }

    public mutating func update(_ fix: RideFix) -> RideProgress {
        if arrived { return progress(.arrived, at: length, speed: validSpeed(fix.speed)) }
        guard fix.timestamp.timeIntervalSinceReferenceDate.isFinite,
              fix.accuracy.isFinite, (0...100).contains(fix.accuracy),
              lastSeen.map({ fix.timestamp > $0 }) ?? true else {
            return progress(.uncertain, at: furthest, speed: nil)
        }
        lastSeen = fix.timestamp
        let speed = validSpeed(fix.speed)
        let matches = segments.map { Self.project(fix.coordinate, onto: $0) }
        guard let closest = matches.min(by: { $0.lateral < $1.lateral }) else {
            return progress(.uncertain, at: furthest, speed: speed)
        }
        let tolerance = max(25, min(75, fix.accuracy * 1.5))
        guard closest.lateral <= tolerance else {
            return progress(.offRoute, at: furthest, speed: speed)
        }

        let chosen: Match
        if let position, let lastMatched {
            let elapsed = max(0, fix.timestamp.timeIntervalSince(lastMatched))
            let reach = max(40, min(elapsed, 300) * 70 + fix.accuracy * 2)
            // Prefer continuity among nearby segments at intersections and
            // reject implausible jumps to another part of a looping route.
            let candidates = matches.filter {
                $0.lateral <= tolerance && abs($0.along - position) <= reach
            }
            guard let candidate = candidates.min(by: {
                let a = $0.lateral + abs($0.along - position) * 0.08
                let b = $1.lateral + abs($1.along - position) * 0.08
                return a < b
            }) else {
                return progress(.uncertain, at: furthest, speed: speed)
            }
            chosen = candidate
            if furthest - chosen.along > max(25, fix.accuracy * 2) {
                self.position = chosen.along
                self.lastMatched = fix.timestamp
                return progress(.wrongWay, at: furthest, speed: speed)
            }
        } else {
            chosen = closest
        }

        position = chosen.along
        lastMatched = fix.timestamp
        // Ignore small forward drift while explicitly stationary. Larger
        // displacement can still advance if the speed estimate is unreliable.
        let drift = max(3, min(15, fix.accuracy * 0.6))
        if speed.map({ $0 < 0.5 }) == true && chosen.along - furthest < drift {
            // Keep the previous committed distance.
        } else {
            furthest = max(furthest, chosen.along)
        }
        let end = route.coordinates[route.coordinates.count - 1]
        if length - furthest <= 20 && Self.distance(fix.coordinate, end) <= max(10, min(20, fix.accuracy)) {
            arrived = true
            furthest = length
            return progress(.arrived, at: length, speed: speed)
        }
        return progress(.tracking, at: furthest, speed: speed)
    }

    private func validSpeed(_ speed: Double?) -> Double? {
        guard let speed, speed.isFinite, (0...70).contains(speed) else { return nil }
        return speed
    }

    private func progress(_ status: RideStatus, at distance: Double, speed: Double?) -> RideProgress {
        let remaining = max(0, length - distance)
        // At an instruction's start, advance to the next instruction.
        var index = min(1, max(0, maneuverOffsets.count - 1))
        while index + 1 < maneuverOffsets.count && distance >= maneuverOffsets[index] + 0.1 {
            index += 1
        }
        if let last = route.steps.last, index == route.steps.count - 1,
           ManeuverClassifier.classify(last).kind != .arrive,
           distance > maneuverOffsets[index] + 0.1 {
            index = route.steps.count
        }
        let next = index < maneuverOffsets.count ? maneuverOffsets[index] : length
        let eta: Double
        if remaining == 0 {
            eta = 0
        } else if let speed, speed >= 1 {
            eta = remaining / speed
        } else {
            eta = route.expectedTravelTime * (remaining / length)
        }
        return RideProgress(status: status, stepIndex: index,
                            distanceToTurn: max(0, next - distance), remaining: remaining,
                            secondsRemaining: eta, speed: speed)
    }

    private static let radius = 6_371_000.0
    private static let radians = Double.pi / 180

    private static func longitudeDelta(_ a: Double, _ b: Double) -> Double {
        var delta = b - a
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        return delta * radians
    }

    private static func distance(_ a: RouteCoordinate, _ b: RouteCoordinate) -> Double {
        let lat = (b.latitude - a.latitude) * radians
        let lon = longitudeDelta(a.longitude, b.longitude)
        let h = pow(sin(lat / 2), 2)
            + cos(a.latitude * radians) * cos(b.latitude * radians) * pow(sin(lon / 2), 2)
        return 2 * radius * asin(sqrt(min(1, max(0, h))))
    }

    private static func project(_ point: RouteCoordinate, onto segment: Segment) -> Match {
        // Local tangent plane with longitude wrapped around the antimeridian.
        let scale = cos((segment.start.latitude + segment.end.latitude) * 0.5 * radians)
        let x = longitudeDelta(segment.start.longitude, segment.end.longitude) * scale
        let y = (segment.end.latitude - segment.start.latitude) * radians
        let px = longitudeDelta(segment.start.longitude, point.longitude) * scale
        let py = (point.latitude - segment.start.latitude) * radians
        let denominator = x * x + y * y
        let t = denominator > 0 ? min(1, max(0, (px * x + py * y) / denominator)) : 0
        let lateral = hypot(px - t * x, py - t * y) * radius
        return Match(along: segment.offset + t * segment.length, lateral: lateral)
    }
}
