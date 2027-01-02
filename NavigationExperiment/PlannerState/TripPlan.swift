import Observation
import NavPlanning

/// An in-memory ordered trip queue. When active, index zero is the current stop.
@available(macOS 14, *)
@MainActor @Observable public final class TripPlan {
    public private(set) var stops: [Destination] = []
    public private(set) var active = false
    public var issue: String?

    private static let limit = 8

    public init() {}

    /// Replaces the inactive queue only after the entire proposal is validated.
    @discardableResult
    public func load(_ stops: [Destination]) -> Bool {
        guard !active else { return reject("End the current trip before loading stops.") }
        guard (1...Self.limit).contains(stops.count) else {
            return reject("A trip must contain one to eight stops.")
        }
        guard !Self.hasAdjacentDuplicates(stops) else {
            return reject("Adjacent stops must be different.")
        }
        self.stops = stops
        issue = nil
        return true
    }

    /// Inserts immediately after the current stop, or first in an inactive queue.
    @discardableResult
    public func insertNext(_ destination: Destination) -> Bool {
        guard stops.count < Self.limit else { return reject("A trip can contain up to eight stops.") }
        var proposed = stops
        proposed.insert(destination, at: active ? 1 : 0)
        guard !Self.hasAdjacentDuplicates(proposed) else {
            return reject("Adjacent stops must be different.")
        }
        stops = proposed
        issue = nil
        return true
    }

    /// Whether a new detour can precede the current stop.
    public func canDetour(to destination: Destination) -> Bool {
        guard active, let current = stops.first, stops.count < Self.limit else { return false }
        return current.coordinate != destination.coordinate
    }

    /// Prepends a detour after the stream accepts its route. The previous
    /// current stop and all subsequent stops remain in order.
    @discardableResult
    public func beginDetour(to destination: Destination) -> Bool {
        guard active, let current = stops.first else {
            return reject("Start a trip before adding a detour.")
        }
        guard stops.count < Self.limit else { return reject("A trip can contain up to eight stops.") }
        guard current.coordinate != destination.coordinate else {
            return reject("The detour is already the current stop.")
        }
        stops.insert(destination, at: 0)
        issue = nil
        return true
    }

    @discardableResult
    public func append(_ destination: Destination) -> Bool {
        guard stops.count < Self.limit else { return reject("A trip can contain up to eight stops.") }
        guard stops.last?.coordinate != destination.coordinate else {
            return reject("The next stop is already in the trip.")
        }
        stops.append(destination)
        issue = nil
        return true
    }

    /// Moves a stop to its final index after removal from the original index.
    @discardableResult
    public func move(_ from: Int, _ to: Int) -> Bool {
        guard stops.indices.contains(from), stops.indices.contains(to) else {
            return reject("Choose a valid stop.")
        }
        guard !active || (from != 0 && to != 0) else {
            return reject("The current stop cannot be moved.")
        }
        guard from != to else { issue = nil; return true }
        var proposed = stops
        let stop = proposed.remove(at: from)
        proposed.insert(stop, at: to)
        guard !Self.hasAdjacentDuplicates(proposed) else {
            return reject("Adjacent stops must be different.")
        }
        stops = proposed
        issue = nil
        return true
    }

    @discardableResult
    public func remove(_ index: Int) -> Bool {
        guard stops.indices.contains(index) else { return reject("Choose a valid stop.") }
        guard !active || index != 0 else { return reject("The current stop cannot be removed.") }
        var proposed = stops
        proposed.remove(at: index)
        guard !Self.hasAdjacentDuplicates(proposed) else {
            return reject("Adjacent stops must be different.")
        }
        stops = proposed
        issue = nil
        return true
    }

    /// Clears queued stops, retaining the current stop during an active trip.
    public func clear() {
        if active {
            stops = Array(stops.prefix(1))
        } else {
            stops = []
        }
        issue = nil
    }

    /// Starts with the supplied destination. Matching coordinates preserve the
    /// existing queue, including its stop labels.
    public func begin(_ first: Destination) {
        if stops.first?.coordinate != first.coordinate { stops = [first] }
        active = true
        issue = nil
    }

    /// Consumes the current stop and returns the next one, if any.
    public func advance() -> Destination? {
        guard active, !stops.isEmpty else { return nil }
        stops.removeFirst()
        active = !stops.isEmpty
        issue = nil
        return stops.first
    }

    public func end() {
        stops = []
        active = false
        issue = nil
    }

    private func reject(_ message: String) -> Bool {
        issue = message
        return false
    }

    private static func hasAdjacentDuplicates(_ stops: [Destination]) -> Bool {
        zip(stops, stops.dropFirst()).contains { $0.0.coordinate == $0.1.coordinate }
    }
}
