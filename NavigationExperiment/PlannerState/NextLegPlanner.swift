import Foundation
import NavPlanning
import Observation

/// Calculates one explicit next leg. The caller owns applying the returned route.
@available(macOS 14, *)
@MainActor @Observable
public final class NextLegPlanner {
    public private(set) var busy = false
    public private(set) var issue: String?

    @ObservationIgnored private var generation: UInt64 = 0
    @ObservationIgnored private var request: Task<Void, Never>?
    @ObservationIgnored private var deadline: Task<Void, Never>?
    @ObservationIgnored private let waitForTimeout: @MainActor () async throws -> Void

    public init() {
        waitForTimeout = { try await Task.sleep(for: .seconds(20)) }
    }

    // Inject the deadline signal for deterministic tests.
    init(waitForTimeout: @escaping @MainActor () async throws -> Void) {
        self.waitForTimeout = waitForTimeout
    }

    public func cancel() {
        generation &+= 1
        request?.cancel()
        deadline?.cancel()
        request = nil
        deadline = nil
        busy = false
        issue = nil
    }

    public func calculate(from origin: RouteCoordinate, to destination: Destination,
                          provider: any RouteProviding, ready: @escaping @MainActor (RouteModel) -> Void) {
        cancel()
        let id = generation
        busy = true
        // The deadline is independent of the provider. A provider that ignores
        // cancellation cannot hold the planner busy past the timeout.
        request = Task { [weak self] in
            do {
                try Task.checkCancellation()
                let routes = try await provider.routes(from: origin, to: destination)
                guard let self, self.generation == id, !Task.isCancelled else { return }
                guard let route = routes.first(where: Self.usable) else {
                    self.finish(id: id, issue: "No driving route was found for the next stop. Try again.")
                    return
                }
                self.finish(id: id, issue: nil)
                ready(route)
            } catch {
                guard let self, self.generation == id, !Task.isCancelled else { return }
                self.finish(id: id, issue: "Could not calculate the next leg. Check your connection and try again.")
            }
        }
        deadline = Task { [weak self, waitForTimeout] in
            do { try await waitForTimeout() } catch { return }
            guard let self, self.generation == id, !Task.isCancelled else { return }
            self.finish(id: id, issue: "The next leg took too long to calculate. Try again.", cancelRequest: true)
        }
    }

    nonisolated private static func usable(_ route: RouteModel) -> Bool {
        route.totalDistance.isFinite && route.totalDistance > 0 &&
            route.expectedTravelTime.isFinite && route.expectedTravelTime > 0 &&
            route.coordinates.count >= 2 &&
            route.coordinates.dropFirst().contains { $0 != route.coordinates[0] }
    }

    private func finish(id: UInt64, issue: String?, cancelRequest: Bool = false) {
        guard generation == id else { return }
        generation &+= 1
        if cancelRequest { request?.cancel() }
        deadline?.cancel()
        request = nil
        deadline = nil
        busy = false
        self.issue = issue
    }
}
