import Foundation
import NavGeometry
import NavManeuvers
import NavPlanning
import NavProjection
import XCTest

@MainActor
private final class FailureRoutes: RouteProviding {
    private(set) var destinations: [Destination] = []
    private(set) var returned = false
    private var continuation: CheckedContinuation<[RouteModel], Error>?

    func routes(from: RouteCoordinate, to: Destination) async throws -> [RouteModel] {
        destinations.append(to)
        defer { returned = true }
        // Intentionally permit a late response after cancellation.
        return try await withCheckedThrowingContinuation { continuation = $0 }
    }

    func finish(_ result: Result<[RouteModel], Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }
}

private final class FailureStream: ReroutingStream, @unchecked Sendable {
    private let lock = NSLock()
    private let accepts: Bool
    private var storedNotices: [RerouteNotice] = []
    private var storedFixes: [RideFix] = []

    init(accepts: Bool = true) { self.accepts = accepts }

    var notices: [RerouteNotice] {
        lock.lock()
        defer { lock.unlock() }
        return storedNotices
    }

    var fixes: [RideFix] {
        lock.lock()
        defer { lock.unlock() }
        return storedFixes
    }

    func setRerouteNotice(_ notice: RerouteNotice) {
        lock.lock()
        storedNotices.append(notice)
        lock.unlock()
    }

    func replaceRoute(_ route: RouteModel, fix: RideFix, course: Double,
                      completion: @escaping @Sendable (Bool) -> Void) {
        lock.lock()
        storedFixes.append(fix)
        lock.unlock()
        completion(accepts)
    }
}

@MainActor
private final class FailureFixSource {
    var value: (RideFix, Double)?
}

final class Nav5FailureTests: XCTestCase {
    private enum Offline: Error { case unavailable }

    @MainActor
    private func eventually(_ condition: @MainActor () -> Bool,
                            file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = Date().addingTimeInterval(2)
        while !condition() && Date() < deadline {
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        XCTAssertTrue(condition(), file: file, line: line)
    }

    @MainActor
    private func fixture() throws -> (Destination, RouteModel, [RideFix]) {
        let points = try [0.0, 0.001].map { try RouteCoordinate(latitude: 0, longitude: $0) }
        let destination = try Destination(name: "Final stop", subtitle: nil, coordinate: points[1])
        let route = try RouteModel(name: "Replacement", coordinates: points, steps: [],
                                   totalDistance: 111, expectedTravelTime: 15)
        let end = Date()
        let fixes = try (0..<4).map { index in
            RideFix(coordinate: try RouteCoordinate(latitude: 0.001, longitude: Double(index) * 0.0001),
                    timestamp: end.addingTimeInterval(Double(index - 3) * 2),
                    accuracy: 3, speed: 10)
        }
        return (destination, route, fixes)
    }

    @MainActor
    private func trigger(_ session: ReroutingSession, fixes: [RideFix], stream: FailureStream) {
        for fix in fixes {
            session.observe(status: .offRoute, fix: fix, course: 90, now: fix.timestamp, stream: stream)
        }
    }

    @MainActor
    func testGPSLostWhilePendingIgnoresLateSuccess() async throws {
        let (destination, route, fixes) = try fixture()
        let provider = FailureRoutes()
        let stream = FailureStream()
        let session = ReroutingSession(destination: destination, provider: provider)
        defer { session.cancel() }
        trigger(session, fixes: fixes, stream: stream)
        await eventually { provider.destinations.count == 1 }
        XCTAssertEqual(stream.notices.last, .calculating)
        let last = try XCTUnwrap(fixes.last)
        session.observe(status: .uncertain, fix: last, course: 90, now: Date(), stream: stream)
        let notices = stream.notices
        provider.finish(.success([route]))
        await eventually { provider.returned }
        // Allow the coordinator's late completion to drain on the main actor.
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(stream.fixes.isEmpty)
        XCTAssertEqual(session.replacements, 0)
        XCTAssertEqual(stream.notices, notices)
        XCTAssertFalse(stream.notices.contains(.restored))
    }

    @MainActor
    func testStaleCurrentFixRejectsSuccessfulResponse() async throws {
        let (destination, route, fixes) = try fixture()
        let last = try XCTUnwrap(fixes.last)
        let source = FailureFixSource()
        source.value = (RideFix(coordinate: last.coordinate, timestamp: Date().addingTimeInterval(-30),
                                accuracy: 3, speed: 10), 90)
        let provider = FailureRoutes()
        let stream = FailureStream()
        let session = ReroutingSession(destination: destination, provider: provider, currentFix: { source.value })
        defer { session.cancel() }
        trigger(session, fixes: fixes, stream: stream)
        await eventually { provider.destinations.count == 1 }
        provider.finish(.success([route]))
        await eventually { stream.notices.last == .unavailable }
        XCTAssertTrue(stream.fixes.isEmpty)
        XCTAssertEqual(session.replacements, 0)
        XCTAssertFalse(stream.notices.contains(.restored))
    }

    @MainActor
    func testRejectedCandidateDoesNotRestore() async throws {
        let (destination, route, fixes) = try fixture()
        let provider = FailureRoutes()
        let stream = FailureStream(accepts: false)
        let session = ReroutingSession(destination: destination, provider: provider)
        defer { session.cancel() }
        trigger(session, fixes: fixes, stream: stream)
        await eventually { provider.destinations.count == 1 }
        provider.finish(.success([route]))
        await eventually { stream.notices.last == .unavailable }
        XCTAssertEqual(stream.fixes, [try XCTUnwrap(fixes.last)])
        XCTAssertEqual(session.replacements, 0)
        XCTAssertFalse(stream.notices.contains(.restored))
    }

    @MainActor
    func testOfflineDeviationDoesNotRepeatWithinBudgetAndRetainsDestination() async throws {
        let (destination, _, fixes) = try fixture()
        let provider = FailureRoutes()
        let stream = FailureStream()
        let session = ReroutingSession(destination: destination, provider: provider)
        defer { session.cancel() }
        trigger(session, fixes: fixes, stream: stream)
        await eventually { provider.destinations.count == 1 }
        provider.finish(.failure(Offline.unavailable))
        await eventually { stream.notices.last == .unavailable }
        let last = try XCTUnwrap(fixes.last)
        // Distinct fixes spanning less than the thirty-second request interval.
        for index in 1...5 {
            let fix = RideFix(coordinate: last.coordinate,
                              timestamp: last.timestamp.addingTimeInterval(Double(index) * 2),
                              accuracy: 3, speed: 10)
            session.observe(status: .offRoute, fix: fix, course: 90, now: fix.timestamp, stream: stream)
        }
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(provider.destinations, [destination])
        XCTAssertEqual(session.requests, 1)
        XCTAssertEqual(session.replacements, 0)
        XCTAssertTrue(stream.fixes.isEmpty)
    }
}
