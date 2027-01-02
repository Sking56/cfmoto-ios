import Foundation
import NavProjection
import XCTest

final class ProjectionEvidenceTests: XCTestCase {
    func testAttributesOnlySameStateDeltas() {
        var evidence = ProjectionEvidence()
        evidence.sample(sent: 10, rendered: 12, fixes: 2, state: .foreground, uptime: 1)
        evidence.sample(sent: 20, rendered: 22, fixes: 4, state: .background, uptime: 2)
        evidence.sample(sent: 25, rendered: 29, fixes: 7, state: .background, uptime: 3)
        evidence.sample(sent: 30, rendered: 33, fixes: 9, state: .protectedDataUnavailable, uptime: 4)
        evidence.sample(sent: 38, rendered: 43, fixes: 13, state: .protectedDataUnavailable, uptime: 5)
        evidence.sample(sent: 50, rendered: 60, fixes: 20, state: .inactive, uptime: 6)
        XCTAssertEqual(evidence.backgroundSent, 5)
        XCTAssertEqual(evidence.backgroundRendered, 7)
        XCTAssertEqual(evidence.backgroundFixes, 3)
        XCTAssertEqual(evidence.protectedSent, 8)
        XCTAssertEqual(evidence.protectedRendered, 10)
        XCTAssertEqual(evidence.protectedFixes, 4)
    }

    func testRetryKeepsFixBaselineButNotTransportBaseline() {
        var evidence = ProjectionEvidence()
        evidence.sample(sent: 100, rendered: 120, fixes: 10, state: .background, uptime: 1)
        evidence.retry()
        evidence.sample(sent: 3, rendered: 4, fixes: 13, state: .background, uptime: 2)
        evidence.sample(sent: 5, rendered: 7, fixes: 14, state: .background, uptime: 3)
        XCTAssertEqual(evidence.backgroundSent, 2)
        XCTAssertEqual(evidence.backgroundRendered, 3)
        XCTAssertEqual(evidence.backgroundFixes, 4)
    }

    func testStallIncludesTrailingSamplesButExcludesStartupAndTransitions() {
        var evidence = ProjectionEvidence()
        evidence.sample(sent: 0, rendered: 0, fixes: 0, state: .background, uptime: 0)
        evidence.sample(sent: 0, rendered: 2, fixes: 0, state: .background, uptime: 20)
        XCTAssertEqual(evidence.longestSendGap, 0)
        evidence.sample(sent: 1, rendered: 3, fixes: 0, state: .background, uptime: 21)
        evidence.sample(sent: 1, rendered: 4, fixes: 0, state: .background, uptime: 23)
        evidence.sample(sent: 1, rendered: 5, fixes: 0, state: .background, uptime: 26)
        XCTAssertEqual(evidence.longestSendGap, 5)
        evidence.sample(sent: 2, rendered: 6, fixes: 0, state: .background, uptime: 30)
        evidence.sample(sent: 2, rendered: 6, fixes: 0, state: .protectedDataUnavailable, uptime: 100)
        XCTAssertEqual(evidence.longestSendGap, 5)
        evidence.sample(sent: 2, rendered: 6, fixes: 0, state: .protectedDataUnavailable, uptime: 108)
        XCTAssertEqual(evidence.longestSendGap, 8)
    }

    func testCounterAndClockResetsDoNotCreateDeltas() {
        var evidence = ProjectionEvidence()
        evidence.sample(sent: 50, rendered: 60, fixes: 10, state: .background, uptime: 10)
        evidence.sample(sent: 2, rendered: 3, fixes: 11, state: .background, uptime: 11)
        evidence.sample(sent: 5, rendered: 7, fixes: 12, state: .background, uptime: 12)
        evidence.sample(sent: 100, rendered: 100, fixes: 100, state: .background, uptime: 1)
        evidence.sample(sent: 101, rendered: 102, fixes: 101, state: .background, uptime: 2)
        XCTAssertEqual(evidence.backgroundSent, 4)
        XCTAssertEqual(evidence.backgroundRendered, 6)
        XCTAssertEqual(evidence.backgroundFixes, 3)
        evidence.sample(sent: -1, rendered: 0, fixes: 0, state: .background, uptime: 3)
        evidence.sample(sent: 200, rendered: 200, fixes: 200, state: .background, uptime: .nan)
        evidence.sample(sent: 300, rendered: 300, fixes: 300, state: .background, uptime: 4)
        XCTAssertEqual(evidence.backgroundSent, 4)
    }

    func testRetryAndProgressBreakStall() {
        var evidence = ProjectionEvidence()
        evidence.sample(sent: 1, rendered: 1, fixes: 0, state: .foreground, uptime: 0)
        evidence.sample(sent: 1, rendered: 2, fixes: 0, state: .foreground, uptime: 2)
        evidence.retry()
        evidence.sample(sent: 0, rendered: 0, fixes: 0, state: .foreground, uptime: 20)
        evidence.sample(sent: 0, rendered: 1, fixes: 0, state: .foreground, uptime: 40)
        XCTAssertEqual(evidence.longestSendGap, 2)
        evidence.sample(sent: 1, rendered: 2, fixes: 0, state: .foreground, uptime: 41)
        evidence.sample(sent: 1, rendered: 3, fixes: 0, state: .foreground, uptime: 44)
        XCTAssertEqual(evidence.longestSendGap, 3)
    }
}
