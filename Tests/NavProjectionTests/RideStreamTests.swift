import Foundation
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
