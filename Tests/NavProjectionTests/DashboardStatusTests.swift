import EasyConnectTransport
import NavProjection
import XCTest

final class DashboardStatusTests: XCTestCase {
    func testProjectsOnlyAllowedEvidence() {
        var snapshot = EasyConnectTestSnapshot()
        snapshot.phase = .failed
        snapshot.failedDuring = .negotiating
        snapshot.failure = .connectionLost
        snapshot.wakeAccepted = true
        snapshot.handshakeSteps = 4
        snapshot.handshakeTotal = 9
        snapshot.startChannel = "private start"
        snapshot.pullChannel = "private pull"
        snapshot.firstFrameMS = 123
        snapshot.encoderResets = 2
        snapshot.detail = "private peer"
        snapshot.recentPXC = ["private payload"]
        snapshot.lastCommand = "private command"
        snapshot.missingSteps = ["private step"]

        let status = DashboardStatus(snapshot: snapshot)
        XCTAssertTrue(status.wakeAccepted)
        XCTAssertEqual(status.handshakeSteps, 4)
        XCTAssertEqual(status.handshakeTotal, 9)
        XCTAssertTrue(status.videoStarted)
        XCTAssertTrue(status.videoPulled)
        XCTAssertEqual(status.firstFrameMS, 123)
        XCTAssertEqual(status.encoderResets, 2)
        XCTAssertEqual(status.failure?.rawValue, "connectionLost")
        XCTAssertEqual(status.phase, .failed)
        XCTAssertEqual(status.failedDuring, .negotiating)

        // An explicit field allowlist catches accidental additions of payloads.
        let fields = Set(Mirror(reflecting: status).children.compactMap(\.label))
        XCTAssertEqual(fields, ["wakeAccepted", "handshakeSteps", "handshakeTotal",
                                "videoStarted", "videoPulled", "firstFrameMS", "longestVideoWriteGap",
                                "encoderResets", "encoderDetail", "failure", "phase", "failedDuring"])
        for child in Mirror(reflecting: status).children {
            XCTAssertFalse(String(describing: child.value).contains("private"))
        }
    }

    func testIntentionalStopIsNotReportedAsAFailure() {
        var snapshot = EasyConnectTestSnapshot()
        snapshot.phase = .stopped
        snapshot.failure = .stopped
        let status = DashboardStatus(snapshot: snapshot)
        XCTAssertEqual(status.phase, .stopped)
        XCTAssertNil(status.failure)
    }

    func testMissingEvidenceAndDefaultStats() {
        let status = DashboardStatus(snapshot: EasyConnectTestSnapshot())
        XCTAssertFalse(status.wakeAccepted)
        XCTAssertFalse(status.videoStarted)
        XCTAssertFalse(status.videoPulled)
        XCTAssertNil(status.firstFrameMS)
        XCTAssertNil(status.longestVideoWriteGap)
        XCTAssertNil(status.failure)
        XCTAssertEqual(status.phase, .idle)
        XCTAssertNil(RideStats(rendered: 0, sent: 0, streaming: false, card: nil).dashboard)
        let stats = RideStats(rendered: 1, sent: 0, streaming: false, card: nil, dashboard: status)
        XCTAssertEqual(stats.dashboard?.phase, .idle)
    }
}
