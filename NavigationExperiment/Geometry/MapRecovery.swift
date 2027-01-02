import Foundation

/// Ride-local retry policy. Connectivity changes never clear a pending failure.
public struct MapRecovery: Sendable {
    private var nextDelay: TimeInterval = 2
    private var pendingFailure = false
    private var available: Bool?

    public init() {}

    /// Marks a failure and returns the delay before the next retry.
    public mutating func failed() -> TimeInterval {
        pendingFailure = true
        let delay = nextDelay
        nextDelay = min(60, delay * 2)
        return delay
    }

    public mutating func succeeded() {
        pendingFailure = false
        nextDelay = 2
    }

    /// Returns true only on an observed offline-to-online transition with a pending failure.
    public mutating func connectivityChanged(available: Bool) -> Bool {
        let restored = self.available == false && available
        self.available = available
        return restored && pendingFailure
    }
}
