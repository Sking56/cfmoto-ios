public enum PlanningError: Error, Equatable {
    case invalidInput, unavailable, invalidResponse
}

@MainActor public protocol DestinationSearching {
    func search(query: String, near: RouteCoordinate?) async throws -> [Destination]
}

@MainActor public protocol RouteProviding {
    func routes(from: RouteCoordinate, to: Destination) async throws -> [RouteModel]
}

public struct RouteAvoidances: Codable, Equatable, Sendable {
    public var tolls: Bool
    public var highways: Bool

    public init(tolls: Bool = false, highways: Bool = false) {
        self.tolls = tolls
        self.highways = highways
    }
}

/// Providers must explicitly support avoidance preferences to honor them.
@MainActor public protocol AvoidanceRouteProviding: RouteProviding {
    func routes(from: RouteCoordinate, to: Destination, avoidances: RouteAvoidances) async throws -> [RouteModel]
}

/// Use this provider for reroutes to apply the same preference snapshot.
@MainActor public struct AvoidingRouteProvider: RouteProviding {
    private let provider: any RouteProviding
    private let avoidances: RouteAvoidances

    public init(provider: any RouteProviding, avoidances: RouteAvoidances) {
        self.provider = provider
        self.avoidances = avoidances
    }

    public func routes(from: RouteCoordinate, to: Destination) async throws -> [RouteModel] {
        if let capable = provider as? any AvoidanceRouteProviding {
            return try await capable.routes(from: from, to: to, avoidances: avoidances)
        }
        guard !avoidances.tolls, !avoidances.highways else { throw PlanningError.unavailable }
        return try await provider.routes(from: from, to: to)
    }
}

/// Owns one pending calculation and one set of alternatives for an explicit origin.
@MainActor public final class RoutePlanner {
    public enum State: Equatable, Sendable {
        case idle
        case calculating(Destination)
        case ready(Destination, [RouteModel], selectedIndex: Int)
        case failed(PlanningError)
    }

    public private(set) var state: State = .idle
    private let provider: any RouteProviding
    private var pending: Task<[RouteModel], Error>?
    private var generation: UInt64 = 0

    public init(provider: any RouteProviding = MapKitRouteProvider()) {
        self.provider = provider
    }

    public func clear() {
        generation &+= 1
        pending?.cancel()
        pending = nil
        state = .idle
    }

    public func calculate(from origin: RouteCoordinate, to destination: Destination,
                          avoidances: RouteAvoidances = .init()) async {
        guard !Task.isCancelled else { return }
        clear()
        let request = generation
        state = .calculating(destination)
        let task = Task { [provider] in
            try Task.checkCancellation()
            return try await AvoidingRouteProvider(provider: provider, avoidances: avoidances)
                .routes(from: origin, to: destination)
        }
        pending = task
        defer { if request == generation { pending = nil } }
        let result = await withTaskCancellationHandler {
            await task.result
        } onCancel: {
            task.cancel()
        }
        guard request == generation else { return }
        guard !Task.isCancelled else { state = .idle; return }
        switch result {
        case .success(let choices):
            state = choices.isEmpty ? .failed(.unavailable) : .ready(destination, choices, selectedIndex: 0)
        case .failure(is CancellationError):
            state = .idle
        case .failure(let error):
            state = .failed(error as? PlanningError ?? .unavailable)
        }
    }

    public func select(index: Int) throws {
        guard case let .ready(destination, routes, _) = state, routes.indices.contains(index) else {
            throw PlanningError.invalidInput
        }
        state = .ready(destination, routes, selectedIndex: index)
    }
}
