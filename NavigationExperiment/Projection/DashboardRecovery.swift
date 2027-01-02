import Foundation
import Network

/// Each user-started test gets one retry budget, including failed verification.
public struct DashboardRecovery {
    private let original: NWEndpoint
    private let deadline: Date
    private var available: Bool
    private var verifying = false

    public init(service: NWEndpoint, deadline: Date, enabled: Bool) {
        original = service
        self.deadline = deadline
        available = enabled
    }

    public mutating func request(_ reason: RideEnd, sent: Int, foreground: Bool, now: Date) -> Bool {
        guard available, foreground, sent > 0, now < deadline,
              reason == .receiverClosed || reason == .transportFailure else { return false }
        available = false
        verifying = true
        return true
    }

    public mutating func accept(_ service: NWEndpoint, foreground: Bool, now: Date) -> Bool {
        defer { verifying = false }
        return verifying && foreground && now < deadline && service == original
    }
}
