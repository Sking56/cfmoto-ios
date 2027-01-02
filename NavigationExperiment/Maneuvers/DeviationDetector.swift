import Foundation
import NavPlanning

/// Confirms sustained tracker deviations using fresh, distinct GPS fixes.
public struct DeviationDetector: Sendable {
    private var lastSeen: Date?
    private var evidence: RideStatus?
    private var started: Date?
    private var anchor: RouteCoordinate?
    private var count = 0
    private var confirmed = false

    public init() {}

    /// Returns true on each qualifying fix once the current deviation is confirmed.
    /// Tracking, arrival, uncertain status and invalid new fixes clear evidence.
    public mutating func observe(status: RideStatus, fix: RideFix, now: Date) -> Bool {
        let time = fix.timestamp.timeIntervalSinceReferenceDate
        // Repeated or out-of-order samples cannot add or clear evidence.
        guard lastSeen.map({ fix.timestamp > $0 }) ?? true else { return false }
        let age = now.timeIntervalSince(fix.timestamp)
        guard time.isFinite, age.isFinite, (0...5).contains(age),
              fix.accuracy.isFinite, (0...25).contains(fix.accuracy) else {
            clearEvidence()
            return false
        }
        let gap = lastSeen.map { fix.timestamp.timeIntervalSince($0) } ?? 0
        lastSeen = fix.timestamp
        guard status == .offRoute || status == .wrongWay else {
            clearEvidence()
            return false
        }
        if evidence != status || gap > 5 {
            clearEvidence()
            evidence = status
            started = fix.timestamp
            anchor = fix.coordinate
        }
        count += 1
        guard let started else { return false }
        let duration = fix.timestamp.timeIntervalSince(started)
        if status == .offRoute {
            confirmed = confirmed || (count >= 3 && duration >= 5)
        } else if let anchor {
            // A reverse status can persist after a single noisy backward fix.
            // Require additional travel from the start of the evidence window.
            let displacement = Self.distance(anchor, fix.coordinate)
            confirmed = confirmed || (count >= 4 && duration >= 10 &&
                                       displacement >= max(20, fix.accuracy * 2))
        }
        return confirmed
    }

    private mutating func clearEvidence() {
        evidence = nil
        started = nil
        anchor = nil
        count = 0
        confirmed = false
    }

    fileprivate static func distance(_ a: RouteCoordinate, _ b: RouteCoordinate) -> Double {
        let radians = Double.pi / 180
        let lat = (b.latitude - a.latitude) * radians
        let lon = (b.longitude - a.longitude) * radians
        let h = pow(sin(lat / 2), 2)
            + cos(a.latitude * radians) * cos(b.latitude * radians) * pow(sin(lon / 2), 2)
        return 12_742_000 * asin(sqrt(min(1, max(0, h))))
    }
}

/// Suppresses initial parking-lot deviations until the rider joins the route
/// or has clearly departed the route's start area. Create a new guard per route.
public struct RouteEntryGuard: Sendable {
    private var released = false
    private var trackingCount = 0
    private var lastSeen: Date?

    public init() {}

    /// True means the caller should suppress deviation alerts and rerouting.
    /// Only distinct, accurate fixes can establish route entry or departure.
    public mutating func update(status: RideStatus, fix: RideFix, start: RouteCoordinate) -> Bool {
        if released { return false }
        guard fix.timestamp.timeIntervalSinceReferenceDate.isFinite,
              lastSeen.map({ fix.timestamp > $0 }) ?? true else {
            return status == .offRoute || status == .wrongWay
        }
        lastSeen = fix.timestamp
        guard fix.accuracy.isFinite, (0...25).contains(fix.accuracy) else {
            trackingCount = 0
            return status == .offRoute || status == .wrongWay
        }
        if DeviationDetector.distance(start, fix.coordinate) > 150 + fix.accuracy {
            released = true
            return false
        }
        if status == .tracking {
            trackingCount += 1
            if trackingCount >= 2 { released = true }
        } else {
            trackingCount = 0
        }
        return !released && (status == .offRoute || status == .wrongWay)
    }
}
