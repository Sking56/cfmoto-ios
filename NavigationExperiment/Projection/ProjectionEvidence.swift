import Foundation

public enum ProjectionState: Sendable {
    case foreground, background, protectedDataUnavailable, inactive
}

/// Sampled evidence only. A delta is attributed to a state only when both
/// endpoints have that state. Counters can reset independently.
public struct ProjectionEvidence: Sendable {
    public private(set) var backgroundSent = 0
    public private(set) var protectedSent = 0
    public private(set) var backgroundRendered = 0
    public private(set) var protectedRendered = 0
    public private(set) var backgroundFixes = 0
    public private(set) var protectedFixes = 0
    public private(set) var longestSendGap: TimeInterval = 0

    private struct Sample: Sendable {
        let state: ProjectionState
        var sent: Int?
        var rendered: Int?
        let fixes: Int
        let uptime: TimeInterval
    }

    private var previous: Sample?
    private var streaming = false
    private var stallStart: TimeInterval?

    public init() {}

    /// Record cumulative counters at a monotonic uptime. A transition or
    /// counter decrease establishes a new baseline for the affected counter.
    public mutating func sample(sent: Int, rendered: Int, fixes: Int,
                                state: ProjectionState, uptime: TimeInterval) {
        guard sent >= 0, rendered >= 0, fixes >= 0, uptime.isFinite, uptime >= 0 else {
            previous = nil
            streaming = false
            stallStart = nil
            return
        }
        let current = Sample(state: state, sent: sent, rendered: rendered, fixes: fixes, uptime: uptime)
        defer { previous = current }
        guard let last = previous, uptime >= last.uptime else {
            streaming = sent > 0
            stallStart = nil
            return
        }
        guard last.state == state else {
            streaming = sent > 0
            stallStart = nil
            return
        }

        let sentDelta = Self.delta(sent, last.sent)
        let renderedDelta = Self.delta(rendered, last.rendered)
        let fixDelta = Self.delta(fixes, last.fixes)
        switch state {
        case .background:
            backgroundSent = Self.add(backgroundSent, sentDelta)
            backgroundRendered = Self.add(backgroundRendered, renderedDelta)
            backgroundFixes = Self.add(backgroundFixes, fixDelta)
        case .protectedDataUnavailable:
            protectedSent = Self.add(protectedSent, sentDelta)
            protectedRendered = Self.add(protectedRendered, renderedDelta)
            protectedFixes = Self.add(protectedFixes, fixDelta)
        case .foreground, .inactive:
            break
        }

        // Only equal sampled counts establish a stall. The interval ending
        // in a changed count is ambiguous, so it does not extend the gap.
        if let lastSent = last.sent, sent == lastSent, streaming {
            let start = stallStart ?? last.uptime
            stallStart = start
            longestSendGap = max(longestSendGap, uptime - start)
        } else {
            stallStart = nil
            streaming = sent > 0
        }
    }

    /// Transport counters may restart. Fixes remain cumulative across retry,
    /// so keep their baseline when the state is unchanged.
    public mutating func retry() {
        previous?.sent = nil
        previous?.rendered = nil
        streaming = false
        stallStart = nil
    }

    private static func delta(_ current: Int, _ previous: Int?) -> Int {
        guard let previous, current >= previous else { return 0 }
        return current - previous
    }

    private static func add(_ a: Int, _ b: Int) -> Int {
        let (sum, overflow) = a.addingReportingOverflow(b)
        return overflow ? Int.max : sum
    }
}
