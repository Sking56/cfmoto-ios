import EasyConnectTransport
import NavProjection
import XCTest

final class EncoderDetailTests: XCTestCase {
    private func status(_ detail: String?, failure: EasyConnectTestError = .encoderFailed) -> DashboardStatus {
        var snapshot = EasyConnectTestSnapshot()
        snapshot.failure = failure
        snapshot.detail = detail
        return DashboardStatus(snapshot: snapshot)
    }

    func testKnownOperationAndCodeDisplay() {
        let result = status("Capture encoder stopped (submit error -12903)")
        XCTAssertEqual(result.encoderDetail, .operation(.submit, -12903))
        XCTAssertEqual(result.encoderDetail?.display, "submit · OSStatus -12903")
        XCTAssertEqual(status("Capture encoder stopped (framework error -1)").encoderDetail, .framework(-1))
        XCTAssertEqual(status("Capture encoder stopped (missing output)").encoderDetail, .reason(.missingOutput))
    }

    func testRejectsUntrustedAndUnrelatedDetails() {
        for detail in [
            "private host 192.168.1.1",
            "Capture encoder stopped (private error -1)",
            "Capture encoder stopped (submit error -1) private",
            "Capture encoder stopped (submit error 999999999999999999999)",
            "Capture encoder stopped (submit error -1 private)",
            String(repeating: "x", count: 200)
        ] {
            XCTAssertNil(status(detail).encoderDetail)
        }
        XCTAssertNil(status("Capture encoder stopped (submit error -1)", failure: .connectionLost).encoderDetail)
        XCTAssertNil(status(nil).encoderDetail)
    }
}
