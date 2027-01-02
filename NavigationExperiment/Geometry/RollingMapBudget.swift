import Foundation

/// A conservative rolling transfer budget. Each bucket expires one full interval
/// after its end, so a reservation can remain charged for one extra bucket.
public struct RollingMapBudget: Sendable {
    private struct Bucket: Sendable {
        let start: TimeInterval
        var bytes: Int
    }

    private let capacity: Int
    private let interval: TimeInterval
    private let bucketWidth: TimeInterval
    private var buckets: [Bucket] = []
    private var latest: (start: TimeInterval, bytes: Int)?
    private var highWater: TimeInterval = 0

    /// Limits the budget to at most 72 MiB. A nonpositive size disables transfers.
    /// Invalid intervals use one hour.
    public init(mebibytes: Int = 36, interval: TimeInterval = 3600) {
        capacity = min(72, max(0, mebibytes)) * 1024 * 1024
        let duration = interval.isFinite && interval > 0 ? max(1, interval) : 3600
        // Keep arithmetic finite even for unreasonable caller-supplied intervals.
        self.interval = min(duration, 31_536_000)
        bucketWidth = self.interval / 60
    }

    /// Charges the full requested response before starting a transfer.
    public mutating func reserve(bytes: Int, at uptime: TimeInterval) -> Bool {
        guard advance(to: uptime), bytes >= 0, bytes <= capacity - used else {
            latest = nil
            return false
        }
        if bytes == 0 {
            latest = nil
            return true
        }
        let start = floor(highWater / bucketWidth) * bucketWidth
        if let last = buckets.indices.last, buckets[last].start == start {
            buckets[last].bytes += bytes
        } else {
            buckets.append(Bucket(start: start, bytes: bytes))
        }
        latest = (start, bytes)
        return true
    }

    /// Refunds no more than the most recent successful reservation. Earlier
    /// reservations remain charged. A failed reserve invalidates refund eligibility.
    public mutating func refund(bytes: Int) {
        guard bytes > 0, let reservation = latest,
              let index = buckets.lastIndex(where: { $0.start == reservation.start }) else { return }
        let amount = min(bytes, reservation.bytes)
        buckets[index].bytes -= amount
        let remaining = reservation.bytes - amount
        latest = remaining > 0 ? (reservation.start, remaining) : nil
        if buckets[index].bytes == 0 { buckets.remove(at: index) }
    }

    /// Seconds until the requested reservation can fit. Infinity means it
    /// cannot fit or the supplied clock value is invalid.
    public mutating func delay(for bytes: Int, at uptime: TimeInterval) -> TimeInterval {
        guard advance(to: uptime), bytes >= 0, bytes <= capacity else { return .infinity }
        var available = capacity - used
        if bytes <= available { return 0 }
        for bucket in buckets {
            available += bucket.bytes
            if bytes <= available {
                return max(0, bucket.start + bucketWidth + interval - uptime)
            }
        }
        return .infinity
    }

    // At most 61 live buckets, independent of the number of reservations.
    internal var bucketCount: Int { buckets.count }

    private var used: Int { buckets.reduce(0) { $0 + $1.bytes } }

    private mutating func advance(to uptime: TimeInterval) -> Bool {
        guard uptime.isFinite, uptime >= 0, uptime <= 1_000_000_000_000 else { return false }
        // A backwards clock cannot expire buckets or create earlier buckets.
        highWater = max(highWater, uptime)
        buckets.removeAll { $0.start + bucketWidth + interval <= highWater }
        if let reservation = latest, !buckets.contains(where: { $0.start == reservation.start }) {
            latest = nil
        }
        return true
    }
}
