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
    public private(set) var searchCenter: RouteCoordinate?
    public private(set) var searchedArea: SearchArea?
    private var searchBias: RouteCoordinate?
    private var biasAttempted = false
    public private(set) var results: [Destination] = []
    public private(set) var searching = false
    public private(set) var busy = false
    public private(set) var error: String?
    public private(set) var origin: RouteCoordinate?
    public private(set) var state: RoutePlanner.State = .idle
    public private(set) var previewing = false
    public private(set) var isDemo = false
    public var sampleSearchOrigin: RouteCoordinate? { isDemo ? DemoTrip.origin : nil }

    private var savedStorage: [Destination] = []
    private var homeStorage: Destination?
    private var workStorage: Destination?
    private var recentStorage: [Destination] = []
    public private(set) var rememberRecents = false
    public private(set) var avoidances = RouteAvoidances()
    public private(set) var placesError: String?

    public var savedPlaces: [Destination] { isDemo ? [] : savedStorage }
    public var home: Destination? { isDemo ? nil : homeStorage }
    public var work: Destination? { isDemo ? nil : workStorage }
    public var recentPlaces: [Destination] { isDemo ? [] : recentStorage }

    private let store: SavedPlacesStore
    private let directions: any RouteProviding
    private let locator: any OriginLocating
    private let suggestions: SearchSuggestions
    private let live: RoutePlanner
    private let demo = RoutePlanner(provider: DemoTrip())
    private var planner: RoutePlanner { isDemo ? demo : live }
    public private(set) var destination: Destination?
    private var generation: UInt64 = 0
    @ObservationIgnored var pending: Task<Void, Never>?

    public init(locator: any OriginLocating, search: any DestinationSearching = MapKitDestinationSearch(),
                directions: any RouteProviding = MapKitRouteProvider(), placesDirectory: URL? = nil) {
        let store = SavedPlacesStore(directory: placesDirectory)
        self.store = store
        self.directions = directions
        self.locator = locator
        suggestions = SearchSuggestions(searcher: search)
        live = RoutePlanner(provider: directions)
        let snapshot = store.load()
        self.savedStorage = snapshot.saved.prefix(50).compactMap(\.destination)
        self.homeStorage = snapshot.home?.destination
        self.workStorage = snapshot.work?.destination
        self.rememberRecents = snapshot.rememberRecents
        self.recentStorage = snapshot.rememberRecents ? snapshot.recent.prefix(10).compactMap(\.destination) : []
        self.avoidances = snapshot.avoidances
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
        update(text, near: nil)
    }

    /// A location hint does not establish a strict search area.
    public func update(_ text: String, near: RouteCoordinate?) {
        guard destination == nil else { return }
        if text == query {
            if let near { biasIfUnscoped(near) }
            return
        }
        biasAttempted = near != nil
        search(text, bias: near)
    }

    /// Apply a newly available fix once to the current unscoped typed query.
    public func biasIfUnscoped(_ center: RouteCoordinate) {
        guard !isDemo, destination == nil, searchCenter == nil, searchedArea == nil,
              !biasAttempted, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        biasAttempted = true
        search(query, bias: center)
    }

    /// Re-run the current query in a different area, even if its text is unchanged.
    public func searchArea(_ center: RouteCoordinate) {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        biasAttempted = true
        search(query, center: center)
    }

    public func searchViewport(_ area: SearchArea) {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        biasAttempted = true
        search(query, center: area.center, area: area)
    }

    /// Start an explicit nearby category search, including from an empty field.
    public func searchNearby(_ query: String, center: RouteCoordinate) {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        biasAttempted = true
        search(query, center: center)
    }

    public func clearSearchCenter() {
        // An explicit clear also opts out of a late location hint for this query.
        biasAttempted = true
        guard searchCenter != nil || searchedArea != nil || searchBias != nil else { return }
        search(query)
    }

    private func search(_ text: String, center: RouteCoordinate? = nil,
                        area: SearchArea? = nil, bias: RouteCoordinate? = nil) {
        reset()
        query = text
        searchCenter = center
        searchedArea = area
        searchBias = bias
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if isDemo {
            results = DemoTrip.places.filter {
                (trimmed.isEmpty || $0.name.localizedCaseInsensitiveContains(trimmed))
                    && (area?.contains($0.coordinate) ?? true)
            }
            return
        }
        guard !trimmed.isEmpty else { return }
        searching = true
        let token = generation
        suggestions.update(query: trimmed, near: bias ?? center, area: area)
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
                await planner.calculate(from: start, to: target, avoidances: isDemo ? .init() : avoidances)
                guard token == generation else { return }
                state = planner.state
                if case .ready = state {
                    if !isDemo && rememberRecents {
                        recentStorage.removeAll { $0 == target }
                        recentStorage.insert(target, at: 0)
                        recentStorage = Array(recentStorage.prefix(10))
                        persistPlaces()
                    }
                    return
                }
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
        if let destination {
            choose(destination)
        } else {
            search(query, center: searchCenter, area: searchedArea, bias: searchBias)
        }
    }

    /// Snapshot the same avoidance settings when constructing a rerouting session.
    public func rerouteProvider() -> any RouteProviding {
        AvoidingRouteProvider(provider: directions, avoidances: avoidances)
    }

    public func setAvoidances(_ value: RouteAvoidances) {
        guard !isDemo, !previewing, value != avoidances else { return }
        avoidances = value
        persistPlaces()
        // Invalidate old alternatives and any in-flight request immediately.
        if let target = destination { choose(target) }
    }

    public func savePlace(_ destination: Destination) {
        guard !isDemo, !savedStorage.contains(destination), savedStorage.count < 50 else { return }
        savedStorage.append(destination)
        persistPlaces()
    }

    public func removePlace(_ destination: Destination) {
        guard !isDemo else { return }
        savedStorage.removeAll { $0 == destination }
        persistPlaces()
    }

    public func setHome(_ destination: Destination?) {
        guard !isDemo else { return }
        homeStorage = destination
        persistPlaces()
    }

    public func setWork(_ destination: Destination?) {
        guard !isDemo else { return }
        workStorage = destination
        persistPlaces()
    }

    public func setRememberRecents(_ enabled: Bool) {
        guard !isDemo else { return }
        rememberRecents = enabled
        if !enabled { recentStorage = [] }
        persistPlaces()
    }

    public func removeRecent(_ destination: Destination) {
        guard !isDemo else { return }
        recentStorage.removeAll { $0 == destination }
        persistPlaces()
    }

    public func clearRecents() {
        guard !isDemo else { return }
        recentStorage = []
        persistPlaces()
    }

    public func clearSavedPlaces() {
        guard !isDemo else { return }
        savedStorage = []
        homeStorage = nil
        workStorage = nil
        persistPlaces()
    }

    private func persistPlaces() {
        let snapshot = PlacesSnapshot(saved: savedStorage.map(PlacesSnapshot.Place.init),
            home: homeStorage.map(PlacesSnapshot.Place.init), work: workStorage.map(PlacesSnapshot.Place.init),
            recent: rememberRecents ? recentStorage.map(PlacesSnapshot.Place.init) : [],
            rememberRecents: rememberRecents, avoidances: avoidances)
        do {
            try store.save(snapshot)
            placesError = nil
        } catch {
            placesError = "Could not save changes on this device."
        }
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
        searchCenter = nil
        searchedArea = nil
        searchBias = nil
        biasAttempted = false
        if isDemo { results = DemoTrip.places }
    }
}
