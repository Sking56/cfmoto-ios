import Foundation
import Network
import NavPlanning
import NavProjection
import XCTest

final class RideStreamTests: XCTestCase {
    private func verifyEnd(_ expected: RideEnd, deadline: Date, code: String, stopFirst: Bool = false) throws {
        let done = expectation(description: "one terminal callback")
        done.assertForOverFulfill = true
        let points = try [0, 0.001].map { try RouteCoordinate(latitude: $0, longitude: 0) }
        let route = try RouteModel(name: "Test", coordinates: points, steps: [],
                                   totalDistance: 111, expectedTravelTime: 11)
        let stream = try RideStream(route: route, code: code, deadline: deadline,
                                    update: { _ in XCTFail("Unexpected nonterminal callback") },
                                    completed: { reason, stats in
            XCTAssertEqual(reason, expected)
            XCTAssertFalse(stats.streaming)
            XCTAssertEqual(stats.sent, 0)
            XCTAssertEqual(stats.rendered, 0)
            done.fulfill()
        })
        if stopFirst { stream.stop(.stopped) }
        stream.start()
        stream.stop(.stopped)
        wait(for: [done], timeout: 2)
    }

    func testDashboardServiceValidation() throws {
        let points = try [0, 0.001].map { try RouteCoordinate(latitude: $0, longitude: 0) }
        let route = try RouteModel(name: "Test", coordinates: points, steps: [],
                                   totalDistance: 111, expectedTravelTime: 11)
        func makeStream(_ endpoint: NWEndpoint) throws -> RideStream {
            try RideStream(route: route, dashboardService: endpoint, deadline: .distantPast,
                           update: { _ in }, completed: { _, _ in })
        }
        XCTAssertNoThrow(try makeStream(.service(name: "Dashboard", type: "_easyconn._tcp",
                                                domain: "local.", interface: nil)))
        XCTAssertThrowsError(try makeStream(.service(name: "Dashboard", type: "_other._tcp",
                                                    domain: "local.", interface: nil)))
        XCTAssertThrowsError(try makeStream(.service(name: "Dashboard", type: "_easyconn._tcp",
                                                    domain: "example.com.", interface: nil)))
        XCTAssertThrowsError(try makeStream(.hostPort(host: "127.0.0.1", port: 10922)))
    }

    func testStopBeforeStartIsTerminal() throws {
        try verifyEnd(.stopped, deadline: .distantFuture, code: "", stopFirst: true)
    }

    func testExpiredSessionNeverConnects() throws {
        try verifyEnd(.timeLimit, deadline: .distantPast, code: "ABC123")
    }

    func testBadCodeNeverConnects() throws {
        try verifyEnd(.transportFailure, deadline: .distantFuture, code: "ZZZ123")
    }
}
