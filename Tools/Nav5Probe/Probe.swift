import Foundation
import NavGeometry
import NavManeuvers
import NavPlanning
@_spi(Testing) import NavProjection

private enum ProbeError: Error { case invalid, timeout }

/// Deliberately allows a cancelled calculation to finish after the original route is rejoined.
@MainActor private final class FixtureProvider: RouteProviding {
    var clock = Date(timeIntervalSince1970: 1_700_000_000)
    var current: (RideFix, Double)?
    var requests = 0
    var returned = false
    var cancelled = false
    var destination: Destination?
    var origin: RouteCoordinate?
    var pending: CheckedContinuation<[RouteModel], Error>?

    func routes(from: RouteCoordinate, to: Destination) async throws -> [RouteModel] {
        requests += 1
        origin = from
        destination = to
        defer { returned = true; cancelled = Task.isCancelled }
        return try await withCheckedThrowingContinuation { pending = $0 }
    }

    func resolve(_ route: RouteModel?) {
        let callback = pending
        pending = nil
        if let route { callback?.resume(returning: [route]) }
        else { callback?.resume(throwing: PlanningError.unavailable) }
    }
}

@main private struct Probe {
    @MainActor static func waitFor(_ ready: () -> Bool) async throws {
        let limit = ContinuousClock.now + .seconds(2)
        while !ready() {
            guard ContinuousClock.now < limit else { throw ProbeError.timeout }
            await Task.yield()
        }
    }

    @MainActor static func run(_ scenario: Scenario) async throws {
        let provider = FixtureProvider()
        let start = provider.clock
        let original = try scenario.route()
        let target = try scenario.destination()
        let stream = try SimulatedStream(route: original)
        let session = ReroutingSession(destination: target, provider: provider,
                                        currentFix: { provider.current }, now: { provider.clock })
        defer { session.cancel(); provider.resolve(nil) }
        var tracking = 0, off = 0, wrong = 0, waiting = 0, join = 0
        var finalTracking = false
        var candidate: RouteModel?
        let successful = scenario == .missedTurn || scenario == .wrongWay
        let delayed = scenario == .gpsLoss || scenario == .rejoin
        for second in 0..<scenario.seconds {
            let now = start.addingTimeInterval(Double(second))
            provider.clock = now
            let sample = try scenario.sample(second: second, start: start)
            if let sample { provider.current = sample }
            let frame = try stream.tick(fix: sample?.0, course: sample?.1, now: now)
            let status = frame.card.progress.status
            finalTracking = status == .tracking
            switch status {
            case .tracking: tracking += 1
            case .offRoute: off += 1
            case .wrongWay: wrong += 1
            case .uncertain: waiting += 1
            case .arrived: throw ProbeError.invalid
            }
            if frame.approachingStart {
                guard !frame.ahead.isEmpty, frame.turn == nil else { throw ProbeError.invalid }
                join += 1
            }
            let fix = provider.current?.0
            let visible = fix.flatMap { (0...10).contains(now.timeIntervalSince($0.timestamp)) ? $0 : nil }
            let stats = RideStats(rendered: second + 1, sent: second + 1, streaming: true,
                                  card: frame.card, fix: visible, approachingStart: frame.approachingStart)
            session.observe(stats: stats, course: provider.current?.1 ?? -1, stream: stream)
            if session.requests > provider.requests {
                try await waitFor { provider.pending != nil }
                guard provider.requests == 1, provider.destination == target,
                      let origin = provider.origin, origin == fix?.coordinate,
                      !frame.approachingStart, stream.notices.contains(.calculating)
                else { throw ProbeError.invalid }
                candidate = try scenario.replacement(from: origin)
            }
            if provider.pending != nil && (!delayed || (scenario == .gpsLoss ? status == .uncertain : finalTracking)) {
                provider.resolve(scenario == .offline ? nil : candidate)
                try await waitFor { provider.returned }
                if delayed {
                    guard provider.cancelled else { throw ProbeError.invalid }
                } else if successful {
                    try await waitFor { session.replacements == 1 }
                } else {
                    try await waitFor { stream.notices.contains(.unavailable) }
                }
            }
        }
        guard finalTracking, provider.pending == nil, provider.requests == session.requests,
              session.requests == (scenario == .parking ? 0 : 1),
              stream.attempts == (successful ? 1 : 0), session.replacements == stream.attempts,
              stream.activeRoute == (successful ? candidate : original) else { throw ProbeError.invalid }
        let result: [String: Any] = [
            "result": "PASS", "scenario": scenario.rawValue, "frames": scenario.seconds,
            "requests": session.requests, "replacements": session.replacements, "off_route": off,
            "wrong_way": wrong, "waiting": waiting, "join": join, "tracking": tracking,
            "unavailable": stream.notices.contains(.unavailable), "restored": stream.notices.contains(.restored),
            "final_tracking": finalTracking
        ]
        print(String(decoding: try JSONSerialization.data(withJSONObject: result, options: .sortedKeys), as: UTF8.self))
    }

    @MainActor static func main() async {
        do {
            guard CommandLine.arguments.count == 2, let scenario = Scenario(rawValue: CommandLine.arguments[1])
            else { throw ProbeError.invalid }
            try await run(scenario)
        } catch {
            print("{\"result\":\"FAIL\"}")
            exit(1)
        }
    }
}
