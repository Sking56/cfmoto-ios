import Foundation
import Observation
import NavPlanning

@MainActor public protocol OriginLocating {
    func locate() async throws -> RouteCoordinate
    func cancel()
}

@available(macOS 14, *)
@MainActor @Observable public final class PlannerModel {
    public private(set) var query = ""
    public private(set) var results: [Destination] = []
    public private(set) var searching = false
    public private(set) var busy = false
    public private(set) var error: String?
    public private(set) var origin: RouteCoordinate?
    public private(set) var state: RoutePlanner.State = .idle
    public private(set) var previewing = false
    public private(set) var isDemo = false

    private let locator: any OriginLocating
    private let suggestions: SearchSuggestions
    private let live: RoutePlanner
    private let demo = RoutePlanner(provider: DemoTrip())
    private var planner: RoutePlanner { isDemo ? demo : live }
    public private(set) var destination: Destination?
    private var generation: UInt64 = 0
    @ObservationIgnored var pending: Task<Void, Never>?

    public init(locator: any OriginLocating, search: any DestinationSearching = MapKitDestinationSearch(),
                directions: any RouteProviding = MapKitRouteProvider()) {
        self.locator = locator
        suggestions = SearchSuggestions(searcher: search)
        live = RoutePlanner(provider: directions)
    }

    private func reset() {
        generation &+= 1
        pending?.cancel()
        pending = nil
        suggestions.cancel()
        planner.clear()
        locator.cancel()
        destination = nil
        origin = nil
        error = nil
        results = []
        busy = false
        searching = false
        previewing = false
        state = .idle
    }

    public func update(_ text: String) {
        guard destination == nil, text != query else { return }
        search(text)
    }

    private func search(_ text: String) {
        reset()
        query = text
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if isDemo {
            results = DemoTrip.places.filter {
                trimmed.isEmpty || $0.name.localizedCaseInsensitiveContains(trimmed)
            }
            return
        }
        guard !trimmed.isEmpty else { return }
        searching = true
        let token = generation
        suggestions.update(query: trimmed)
        pending = Task {
            await suggestions.waitForResults()
            guard token == generation else { return }
            searching = false
            if suggestions.error != nil {
                error = "Search is unavailable. Check your connection or try a shorter search."
            } else {
                results = suggestions.results
            }
        }
    }

    public func choose(_ target: Destination) {
        let savedResults = results
        reset()
        results = savedResults
        destination = target
        busy = true
        let token = generation
        pending = Task {
            guard token == generation else { return }
            defer { if token == generation { busy = false } }
            do {
                let start = isDemo ? DemoTrip.origin : try await locator.locate()
                guard token == generation else { return }
                origin = start
                state = .calculating(target)
                await planner.calculate(from: start, to: target)
                guard token == generation else { return }
                state = planner.state
                if case .ready = state { return }
                error = "No driving route available. Try another destination or check your connection."
            } catch {
                guard token == generation else { return }
                self.error = (error as? LocalizedError)?.errorDescription ?? "Unable to find your location."
            }
        }
    }

    public func changeDestination() {
        guard destination != nil else { return }
        let savedResults = results
        reset()
        results = savedResults
    }

    public func retry() {
        if let destination { choose(destination) } else { search(query) }
    }

    public func select(_ index: Int) {
        guard !previewing else { return }
        do {
            try planner.select(index: index)
            state = planner.state
        } catch { return }
    }

    public func startRide() {
        guard case .ready = state else { return }
        previewing = true
    }

    public func cancel() { search("") }

    public func toggleDemo() {
        reset()
        isDemo.toggle()
        query = ""
        if isDemo { results = DemoTrip.places }
    }
}
