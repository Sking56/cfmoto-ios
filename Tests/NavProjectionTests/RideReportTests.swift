import Foundation
import NavProjection
import XCTest

final class RideReportTests: XCTestCase {
    func testAggregateExportAndRates() throws {
        var evidence = ProjectionEvidence()
        evidence.sample(sent: 10, rendered: 12, fixes: 1, state: .background, uptime: 1)
        evidence.sample(sent: 30, rendered: 35, fixes: 3, state: .background, uptime: 2)
        let report = RideReport(elapsed: 10, rendered: 100, sent: 90, fixes: 4,
                                longestFixGap: 3, longestWriteGap: 0.25, batteryChange: -0.05,
                                thermal: .fair, retries: 1, evidence: evidence)
        XCTAssertEqual(report.renderedFPS, 10)
        XCTAssertEqual(report.sentFPS, 9)
        XCTAssertEqual(try XCTUnwrap(report.batteryChangePercentagePoints), -5, accuracy: 0.001)
        XCTAssertEqual(report.projection?.backgroundSent, 20)
        XCTAssertEqual(report.projection?.backgroundFixes, 2)

        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: report.jsonData()) as? [String: Any])
        XCTAssertEqual(Set(json.keys), Set([
            "schemaVersion", "elapsed", "rendered", "sent", "fixes", "renderedFPS", "sentFPS",
            "longestFixGap", "longestWriteGap", "batteryChangePercentagePoints",
            "peakThermalState", "retries", "projection"
        ]))
        XCTAssertEqual(json["peakThermalState"] as? String, "fair")
        let projection = try XCTUnwrap(json["projection"] as? [String: Any])
        XCTAssertEqual(Set(projection.keys), Set([
            "backgroundSent", "backgroundRendered", "backgroundFixes", "protectedSent",
            "protectedRendered", "protectedFixes", "longestSampledSendGap"
        ]))
    }

    func testInvalidAndExtremeMeasurementsRemainJSONSafe() throws {
        let report = RideReport(elapsed: .nan, rendered: Int.max, sent: -1, fixes: Int.min,
                                longestFixGap: .infinity, longestWriteGap: -.infinity,
                                batteryChange: .nan, thermal: .unknown, retries: -5)
        XCTAssertEqual(report.elapsed, 0)
        XCTAssertEqual(report.rendered, 100_000_000)
        XCTAssertEqual(report.sent, 0)
        XCTAssertEqual(report.fixes, 0)
        XCTAssertEqual(report.renderedFPS, 0)
        XCTAssertEqual(report.longestFixGap, 0)
        XCTAssertNil(report.longestWriteGap)
        XCTAssertNil(report.batteryChangePercentagePoints)
        XCTAssertNil(report.projection)
        XCTAssertNoThrow(try JSONSerialization.jsonObject(with: report.jsonData()))
    }

    func testDurationsRatesAndBatteryAreBounded() {
        let fast = RideReport(elapsed: 0.001, rendered: 100, sent: 100, fixes: 1,
                              longestFixGap: 1e20, longestWriteGap: 1e20, batteryChange: 10,
                              thermal: .critical, retries: Int.max)
        XCTAssertEqual(fast.renderedFPS, 240)
        XCTAssertEqual(fast.sentFPS, 240)
        XCTAssertEqual(fast.longestFixGap, 604_800)
        XCTAssertEqual(fast.longestWriteGap, 604_800)
        XCTAssertEqual(fast.batteryChangePercentagePoints, 100)
        XCTAssertEqual(fast.retries, 100_000_000)
        let long = RideReport(elapsed: 1e20, rendered: 0, sent: 0, fixes: 0,
                              longestFixGap: -1, batteryChange: nil, thermal: .nominal, retries: 0)
        XCTAssertEqual(long.elapsed, 604_800)
    }
}
