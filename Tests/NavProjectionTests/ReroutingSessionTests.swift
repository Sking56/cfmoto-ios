import Foundation
import NavGeometry
import NavManeuvers
import NavPlanning
import NavProjection
import XCTest

@MainActor
private final class ControlledRoutes: RouteProviding {
    private(set) var requests: [(RouteCoordinate, Destination)] = []
    private(set) var returned = false
    private var continuation: CheckedContinuation<[RouteModel], Error>?

    func routes(from: RouteCoordinate, to: Destination) async throws -> [RouteModel] {
        requests.append((from, to))
        defer { returned = true }
        // Deliberately allow a cancelled request to return late.
        return try await withCheckedThrowingContinuation { continuation = $0 }
    }

    func succeed(_ route: RouteModel) {
        continuation?.resume(returning: [route])
        continuation = nil
    }

    func fail() {
        continuation?.resume(throwing: PlanningError.unavailable)
        continuation = nil
    }
}

private final class RecordingReroutingStream: ReroutingStream, @unchecked Sendable {
    struct Replacement: Equatable {
        let route: RouteModel
        let fix: RideFix
        let course: Double
    }

    private let lock = NSLock()
    private var recordedNotices: [RerouteNotice] = []
    private var recordedReplacements: [Replacement] = []

    var notices: [RerouteNotice] {
        lock.lock()
        defer { lock.unlock() }
        return recordedNotices
    }

    var replacements: [Replacement] {
        lock.lock()
        defer { lock.unlock() }
        return recordedReplacements
    }

    func setRerouteNotice(_ notice: RerouteNotice) {
        lock.lock()
        recordedNotices.append(notice)
        lock.unlock()
    }

    func replaceRoute(_ route: RouteModel, fix: RideFix, course: Double,
                      completion: @escaping @Sendable (Bool) -> Void) {
        lock.lock()
        recordedReplacements.append(Replacement(route: route, fix: fix, course: course))
        lock.unlock()
        completion(true)
    }
}

final class ReroutingSessionTests: XCTestCase {
    @MainActor
    private func eventually(_ condition: @MainActor () -> Bool,
                            file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = Date().addingTimeInterval(2)
        while !condition() && Date() < deadline {
            await Task.yield()
        }
        XCTAssertTrue(condition(), file: file, line: line)
    }

    @MainActor
    private func fixture() throws -> (Destination, RouteModel, [RideFix]) {
        let points = try [0.0, 0.001].map { try RouteCoordinate(latitude: 0, longitude: $0) }
        let destination = try Destination(name: "Destination", subtitle: nil, coordinate: points[1])
        let route = try RouteModel(name: "Replacement", coordinates: points, steps: [],
                                   totalDistance: 111, expectedTravelTime: 15)
        let end = Date()
        let fixes = try [0.0, 0.0001, 0.0002].enumerated().map { index, longitude in
            RideFix(coordinate: try RouteCoordinate(latitude: 0.001, longitude: longitude),
                    timestamp: end.addingTimeInterval(Double(index - 2) * 3), accuracy: 3, speed: 10)
        }
        return (destination, route, fixes)
    }

    @MainActor
    private func trigger(_ session: ReroutingSession, fixes: [RideFix],
                         stream: RecordingReroutingStream) {
        for fix in fixes {
            session.observe(status: .offRoute, fix: fix, course: 90, now: fix.timestamp, stream: stream)
        }
    }

    @MainActor
    func testSustainedDeviationReplacesRouteAndRestoresNotice() async throws {
        let (destination, route, fixes) = try fixture()
        let provider = ControlledRoutes()
        let stream = RecordingReroutingStream()
        let session = ReroutingSession(destination: destination, provider: provider)
        trigger(session, fixes: fixes, stream: stream)
        await eventually { provider.requests.count == 1 }
        XCTAssertEqual(provider.requests.first?.0, fixes.last?.coordinate)
        XCTAssertEqual(provider.requests.first?.1, destination)
        XCTAssertTrue(stream.notices.contains(.calculating))
        provider.succeed(route)
        await eventually { stream.notices.last == .restored }
        XCTAssertEqual(stream.replacements, [
            .init(route: route, fix: try XCTUnwrap(fixes.last), course: 90)
        ])
        session.cancel()
    }

    @MainActor
    func testTrackingBeforeResponseCancelsReplacement() async throws {
        let (destination, route, fixes) = try fixture()
        let provider = ControlledRoutes()
        let stream = RecordingReroutingStream()
        let session = ReroutingSession(destination: destination, provider: provider)
        trigger(session, fixes: fixes, stream: stream)
        await eventually { provider.requests.count == 1 }
        let last = try XCTUnwrap(fixes.last)
        let tracking = RideFix(coordinate: last.coordinate, timestamp: last.timestamp.addingTimeInterval(1),
                               accuracy: 3, speed: 10)
        session.observe(status: .tracking, fix: tracking, course: 90, now: tracking.timestamp, stream: stream)
        provider.succeed(route)
        await eventually { provider.returned }
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(stream.replacements.count, 0)
        session.cancel()
    }

    @MainActor
    func testFailureShowsUnavailableWithoutReplacing() async throws {
        let (destination, _, fixes) = try fixture()
        let provider = ControlledRoutes()
        let stream = RecordingReroutingStream()
        let session = ReroutingSession(destination: destination, provider: provider)
        trigger(session, fixes: fixes, stream: stream)
        await eventually { provider.requests.count == 1 }
        provider.fail()
        await eventually { stream.notices.last == .unavailable }
        XCTAssertTrue(stream.replacements.isEmpty)
        XCTAssertFalse(stream.notices.contains(.restored))
        session.cancel()
    }

    @MainActor
    func testCancelIgnoresLateResponse() async throws {
        let (destination, route, fixes) = try fixture()
        let provider = ControlledRoutes()
        let stream = RecordingReroutingStream()
        let session = ReroutingSession(destination: destination, provider: provider)
        trigger(session, fixes: fixes, stream: stream)
        await eventually { provider.requests.count == 1 }
        session.cancel()
        let notices = stream.notices
        provider.succeed(route)
        await eventually { provider.returned }
        for _ in 0..<20 { await Task.yield() }
        XCTAssertTrue(stream.replacements.isEmpty)
        XCTAssertEqual(stream.notices, notices)
    }
}
