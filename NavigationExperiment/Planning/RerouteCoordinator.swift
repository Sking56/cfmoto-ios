import Foundation

/// Coordinates one reroute at a time. Rejected requests and cancellations do not call completion.
@MainActor public final class RerouteCoordinator {
    private let provider: any RouteProviding
    private let timeout: UInt64
    private let minimumInterval: TimeInterval
    private let now: @MainActor () -> TimeInterval
    private let sleep: @MainActor (UInt64) async throws -> Void
    private var lastStart: TimeInterval?
    private var generation: UInt64 = 0
    private var calculation: Task<Void, Never>?
    private var deadline: Task<Void, Never>?

    /// Requests are spaced at least thirty seconds apart and time out after ten seconds.
    public convenience init(provider: any RouteProviding) {
        self.init(provider: provider, timeout: 10_000_000_000, minimumInterval: 30,
                  now: { ProcessInfo.processInfo.systemUptime },
                  sleep: { try await Task.sleep(nanoseconds: $0) })
    }

    internal init(provider: any RouteProviding, timeout: UInt64, minimumInterval: TimeInterval,
                  now: @escaping @MainActor () -> TimeInterval,
                  sleep: @escaping @MainActor (UInt64) async throws -> Void) {
        self.provider = provider
        self.timeout = timeout
        self.minimumInterval = minimumInterval
        self.now = now
        self.sleep = sleep
    }

    /// Returns false while busy or throttled. Accepted requests complete once with a route or nil
    /// on failure, empty results, or timeout, unless cancelled.
    @discardableResult
    public func request(from: RouteCoordinate, to: Destination,
                        completion: @escaping @MainActor (RouteModel?) -> Void) -> Bool {
        let time = now()
        guard calculation == nil,
              lastStart.map({ time - $0 >= minimumInterval }) ?? true else { return false }
        lastStart = time
        generation &+= 1
        let id = generation
        calculation = Task { [weak self, provider] in
            let route: RouteModel?
            do {
                try Task.checkCancellation()
                let routes = try await provider.routes(from: from, to: to)
                route = routes.filter {
                    $0.expectedTravelTime.isFinite && $0.expectedTravelTime > 0 &&
                    $0.totalDistance.isFinite && $0.totalDistance > 0 && $0.coordinates.count >= 2
                }.min { $0.expectedTravelTime < $1.expectedTravelTime }
            } catch {
                route = nil
            }
            self?.finish(id: id, route: route, completion: completion)
        }
        deadline = Task { [weak self, sleep, timeout] in
            do { try await sleep(timeout) } catch { return }
            guard !Task.isCancelled else { return }
            self?.finish(id: id, route: nil, completion: completion)
        }
        return true
    }

    /// Invalidates the active request even if the provider ignores task cancellation.
    /// The throttle remains in effect after cancellation.
    public func cancel() {
        generation &+= 1
        calculation?.cancel()
        deadline?.cancel()
        calculation = nil
        deadline = nil
    }

    private func finish(id: UInt64, route: RouteModel?,
                        completion: @MainActor (RouteModel?) -> Void) {
        guard id == generation else { return }
        cancel()
        completion(route)
    }
}
