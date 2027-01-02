import Foundation

/// Interpolates only the displayed route distance. The matched position remains
/// the upper bound, and guidance continues to use the unfiltered match.
struct CameraMotion: Sendable {
    private var from: Double?
    private var target: Double?
    private var began: Date?
    private var duration = 0.0
    private var lastFix: Date?
    private var lastNow: Date?

    init() {}

    mutating func reset() {
        self = CameraMotion()
    }

    mutating func update(position: Double, speed: Double?, fixTime: Date, now: Date) -> Double {
        guard position.isFinite, position >= 0 else {
            reset()
            return 0
        }
        guard fixTime.timeIntervalSinceReferenceDate.isFinite,
              now.timeIntervalSinceReferenceDate.isFinite,
              now >= fixTime, now.timeIntervalSince(fixTime) <= 3 else {
            reset()
            return position
        }

        func snap(_ motion: inout CameraMotion) -> Double {
            motion.from = position
            motion.target = position
            motion.began = now
            motion.duration = 0
            motion.lastFix = fixTime
            motion.lastNow = now
            return position
        }

        guard let lastFix, let lastNow, let target,
              now >= lastNow, fixTime >= lastFix else { return snap(&self) }
        let displayed = min(position, value(at: now) ?? target)
        self.lastNow = now

        if fixTime == lastFix {
            // A correction to an existing fix must never leave the camera
            // beyond that match.
            if position < target { return snap(&self) }
            return displayed
        }

        let interval = fixTime.timeIntervalSince(lastFix)
        let change = position - displayed
        guard interval > 0, interval <= 3, change >= 0 else { return snap(&self) }
        let validSpeed = speed.flatMap { $0.isFinite && (0...70).contains($0) ? $0 : nil }
        let jumpLimit = min(75, max(25, (validSpeed ?? 10) * interval * 2))
        guard change <= jumpLimit else { return snap(&self) }

        self.lastFix = fixTime
        if (validSpeed ?? 0) < 1, change <= 5 {
            // Hold small stationary changes without accumulating frame drift.
            from = displayed
            self.target = displayed
            began = now
            duration = 0
            return displayed
        }
        from = displayed
        self.target = position
        began = now
        duration = min(0.7, max(0.15, interval * 0.7))
        return displayed
    }

    private func value(at now: Date) -> Double? {
        guard let from, let target, let began else { return nil }
        guard duration > 0 else { return target }
        let t = min(1, max(0, now.timeIntervalSince(began) / duration))
        let eased = t * t * (3 - 2 * t)
        return from + (target - from) * eased
    }
}
