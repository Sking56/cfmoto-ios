import Foundation
import NavGeometry
import NavManeuvers
import NavPlanning

public protocol ReroutingStream: AnyObject, Sendable {
    func setRerouteNotice(_ notice: RerouteNotice)
    func replaceRoute(_ route: RouteModel, fix: RideFix, course: Double,
                      completion: @escaping @Sendable (Bool) -> Void)
}

extension RideStream: ReroutingStream {}

/// One destination and one request budget for the entire ride, including a transport retry.
@MainActor public final class ReroutingSession {
    private let destination: Destination
    private let coordinator: RerouteCoordinator
    private var detector = DeviationDetector()
    private var latest: (RideFix, Double)?
    private var pending: UUID?
    private var notice = RerouteNotice.none
    private var clearNotice: Task<Void, Never>?
    private weak var output: (any ReroutingStream)?
    private let now: @MainActor () -> Date
    private let currentFix: @MainActor () -> (RideFix, Double)?
    public var didReplace: ((RouteModel) -> Void)?
    public private(set) var requests = 0
    public private(set) var replacements = 0

    public convenience init(destination: Destination, provider: any RouteProviding,
                currentFix: @escaping @MainActor () -> (RideFix, Double)? = { nil }) {
        self.init(destination: destination, provider: provider, currentFix: currentFix, now: { Date() })
    }

    @_spi(Testing) public init(destination: Destination, provider: any RouteProviding,
                              currentFix: @escaping @MainActor () -> (RideFix, Double)?,
                              now: @escaping @MainActor () -> Date) {
        self.now = now
        self.destination = destination
        coordinator = RerouteCoordinator(provider: provider)
        self.currentFix = currentFix
    }

    /// Use the same route-entry and streaming gates on the phone and in simulation.
    public func observe(stats: RideStats, course: Double, stream: any ReroutingStream) {
        guard stats.streaming, !stats.approachingStart, let fix = stats.fix,
              let status = stats.card?.progress.status else {
            cancel()
            return
        }
        observe(status: status, fix: fix, course: course, now: now(), stream: stream)
    }

    public func observe(status: RideStatus, fix: RideFix, course: Double, now: Date,
                        stream: any ReroutingStream) {
        output = stream
        if status == .tracking || status == .arrived || status == .uncertain ||
            !(0...5).contains(now.timeIntervalSince(fix.timestamp)) || !(0...25).contains(fix.accuracy) {
            let rejoined = status == .tracking && (notice == .calculating || notice == .unavailable)
            if status == .tracking && notice == .restored { return }
            cancel()
            if rejoined { output = stream; display(.restored) }
            return
        }
        guard latest.map({ fix.timestamp > $0.0.timestamp }) ?? true else { return }
        latest = (fix, course)
        guard detector.observe(status: status, fix: fix, now: now), pending == nil else { return }
        let token = UUID()
        guard coordinator.request(from: fix.coordinate, to: destination, completion: { [weak self] route in
            self?.apply(route, token: token)
        }) else { return }
        pending = token
        requests += 1
        display(.calculating)
    }

    private func apply(_ route: RouteModel?, token: UUID) {
        guard pending == token, let output else { return }
        guard let route, let (fix, course) = currentFix() ?? latest,
              (0...5).contains(now().timeIntervalSince(fix.timestamp)),
              (0...25).contains(fix.accuracy) else {
            pending = nil
            display(.unavailable)
            return
        }
        output.replaceRoute(route, fix: fix, course: course) { [weak self] accepted in
            Task { @MainActor in
                guard let self, self.pending == token else { return }
                self.pending = nil
                if accepted {
                    self.replacements += 1
                    self.didReplace?(route)
                    self.detector = DeviationDetector()
                    self.latest = nil
                }
                self.display(accepted ? .restored : .unavailable)
            }
        }
    }

    public func cancel() {
        coordinator.cancel()
        pending = nil
        latest = nil
        detector = DeviationDetector()
        display(.none)
        output = nil
    }

    private func display(_ next: RerouteNotice) {
        guard next != notice else { return }
        clearNotice?.cancel()
        notice = next
        output?.setRerouteNotice(next)
        if next == .restored {
            clearNotice = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
                self?.display(.none)
            }
        }
    }
}
