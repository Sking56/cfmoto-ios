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
    public func update(query: String, near: RouteCoordinate? = nil) {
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
                let results = try await searcher.search(query: query, near: near)
                guard let self, self.generation == generation, !Task.isCancelled else { return }
                self.results = results
                self.pendingTask = nil
            } catch {
                guard let self, self.generation == generation, !Task.isCancelled else { return }
                self.error = error
                self.pendingTask = nil
            }
        }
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
