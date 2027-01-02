import Foundation

/// Debounces destination searches and exposes the most recent results on the main actor.
@MainActor
public final class SearchSuggestions {
    public private(set) var results: [Destination] = []
    public private(set) var error: (any Error)?

    private let searcher: any DestinationSearching
    private let delay: Duration
    private var generation = UUID()
    private(set) var pendingTask: Task<Void, Never>?

    public init(searcher: any DestinationSearching, delay: Duration = .milliseconds(300)) {
        self.searcher = searcher
        self.delay = delay
    }

    /// Replaces any pending search. Blank queries clear the current results immediately.
    public func update(query: String, near: RouteCoordinate? = nil, area: SearchArea? = nil) {
        cancel()
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        let generation = self.generation
        let searcher = self.searcher
        let delay = self.delay
        pendingTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: delay)
                try Task.checkCancellation()
                let results: [Destination]
                if let area, let scoped = searcher as? any AreaDestinationSearching {
                    results = try await scoped.search(query: query, in: area)
                } else {
                    results = try await searcher.search(query: query, near: area?.center ?? near)
                }
                let filtered: [Destination]
                if let area {
                    filtered = results.filter { area.contains($0.coordinate) }
                } else if let near {
                    filtered = Self.prioritize(results, near: near)
                } else {
                    filtered = results
                }
                guard let self, self.generation == generation, !Task.isCancelled else { return }
                self.results = filtered
                self.pendingTask = nil
            } catch {
                guard let self, self.generation == generation, !Task.isCancelled else { return }
                self.error = error
                self.pendingTask = nil
            }
        }
    }

    /// Rank nearby results by distance, then retain provider order for distant
    /// address matches. The hint never removes a result.
    static func prioritize(_ results: [Destination], near: RouteCoordinate) -> [Destination] {
        func distance(_ point: RouteCoordinate) -> Double {
            let radians = Double.pi / 180
            let lat = (point.latitude - near.latitude) * radians
            let lon = (point.longitude - near.longitude) * radians
            let h = pow(sin(lat / 2), 2) + cos(near.latitude * radians)
                * cos(point.latitude * radians) * pow(sin(lon / 2), 2)
            return 2 * 6_371_000 * asin(sqrt(min(1, max(0, h))))
        }
        var local: [(destination: Destination, distance: Double, index: Int)] = []
        var distant: [Destination] = []
        for (index, result) in results.enumerated() {
            let meters = distance(result.coordinate)
            if meters <= 10_000 {
                local.append((result, meters, index))
            } else {
                distant.append(result)
            }
        }
        local.sort {
            $0.distance == $1.distance ? $0.index < $1.index : $0.distance < $1.distance
        }
        return local.map { $0.destination } + distant
    }

    public func waitForResults() async { await pendingTask?.value }

    /// Cancels pending work and clears the visible state.
    public func cancel() {
        generation = UUID()
        pendingTask?.cancel()
        pendingTask = nil
        results = []
        error = nil
    }
}
