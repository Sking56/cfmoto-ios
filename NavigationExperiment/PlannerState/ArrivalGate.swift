/// Receives events in the stream's serial order. If a rider requests a change
/// while an arrival is in flight, the acknowledgement decides which wins.
public struct ArrivalGate {
    private var pending = false
    private var arrived = false

    public init() {}

    public mutating func beginChange() {
        pending = true
        arrived = false
    }

    /// True when the current stop should be consumed immediately.
    public mutating func arrival() -> Bool {
        guard pending else { return true }
        arrived = true
        return false
    }

    /// A successful change supersedes an arrival from the previous leg.
    /// A failed change leaves the stream in the state reached before the change.
    public mutating func acknowledge(accepted: Bool) -> Bool {
        defer { self = ArrivalGate() }
        return !accepted && arrived
    }
}
