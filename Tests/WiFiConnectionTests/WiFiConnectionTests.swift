import Foundation
import Combine
import CapturedVideo
import CoreMedia
import CoreVideo
import Network
import OpenCFMotoCore
import EasyConnectTransport
import XCTest
@testable import WiFiConnection

private let testService = NWEndpoint.service(name: "Fixture", type: "_EasyConn._tcp.", domain: "local.", interface: nil)
private let syntheticQR = "https://pairing.example.invalid/?ssid=SYNTHETIC-AP&pwd=fixture-only-0001&auth=wpa2-psk&action=9"

@MainActor
private final class FakeJoining: WiFiJoining {
    var available = true
    var configurations: [String] = []
    var applyCalls: [WiFiJoinPlan] = []
    var configuredCallbacks: [@MainActor ([String]) -> Void] = []
    var applyCallbacks: [@MainActor (WiFiJoinOutcome) -> Void] = []
    var associationCallbacks: [@MainActor (String?) -> Void] = []
    var removals: [String] = []
    var removeWorks = true
    func configuredSSIDs(_ completion: @escaping @MainActor ([String]) -> Void) { configuredCallbacks.append(completion) }
    func apply(_ plan: WiFiJoinPlan, completion: @escaping @MainActor (WiFiJoinOutcome) -> Void) {
        applyCalls.append(plan); applyCallbacks.append(completion)
    }
    func currentSSID(_ completion: @escaping @MainActor (String?) -> Void) { associationCallbacks.append(completion) }
    func removeConfiguration(ssid: String) {
        removals.append(ssid)
        if removeWorks { configurations.removeAll { $0 == ssid } }
    }
    func configured() { configuredCallbacks.removeFirst()(configurations) }
    func applied(_ outcome: WiFiJoinOutcome = .applied) {
        if outcome == .applied { configurations = ["SYNTHETIC-AP"] }
        applyCallbacks.removeFirst()(outcome)
    }
    func associated(_ ssid: String? = "SYNTHETIC-AP") { associationCallbacks.removeFirst()(ssid) }
}

@MainActor
private final class FakeEndpoint: WiFiEndpointChecking {
    var starts: [WiFiCheckTarget] = []
    var discoveries: [@MainActor () -> Void] = []
    var completions: [@MainActor (WiFiEndpointOutcome) -> Void] = []
    var cancellations = 0
    func start(_ endpoint: WiFiCheckTarget, found: @escaping @MainActor () -> Void,
               completion: @escaping @MainActor (WiFiEndpointOutcome) -> Void) {
        discoveries.append(found)
        starts.append(endpoint); completions.append(completion)
    }
    func cancel() { cancellations += 1 }
}

@MainActor
private final class FakeClock {
    final class Job {
        let seconds: TimeInterval
        let action: @MainActor () -> Void
        var cancelled = false
        init(_ seconds: TimeInterval, _ action: @escaping @MainActor () -> Void) { self.seconds = seconds; self.action = action }
    }
    var jobs: [Job] = []
    func schedule(_ seconds: TimeInterval, _ action: @escaping @MainActor () -> Void) -> (() -> Void) {
        let job = Job(seconds, action); jobs.append(job)
        return { job.cancelled = true }
    }
    func fire(_ seconds: TimeInterval) {
        guard let job = jobs.last(where: { $0.seconds == seconds && !$0.cancelled }) else {
            XCTFail("Missing scheduled deadline"); return
        }
        job.cancelled = true; job.action()
    }
}

@MainActor
private struct Harness {
    let joining = FakeJoining()
    let endpoint = FakeEndpoint()
    let clock = FakeClock()
    let model: WiFiConnectionModel
    init(qr: String = syntheticQR) {
        model = WiFiConnectionModel(joining: joining, checking: endpoint, schedule: clock.schedule)
        model.importPairing(qr); model.endpointInput = "192.168.50.2"
    }
    func joiningStarted() { model.connect(); joining.configured() }
    func checkingStarted() { joiningStarted(); joining.applied(); joining.associated() }
}

final class WiFiConnectionTests: XCTestCase {
    @MainActor func testNegotiatingBurstsKeepPhaseBoundaries() async {
        let delivery = MirrorSnapshotDelivery(mirror: true)
        var received: [(EasyConnectTestPhase, Int)] = []
        let receive: @MainActor @Sendable (EasyConnectTestSnapshot) -> Void = {
            received.append(($0.phase, $0.frames))
        }
        var snapshot = EasyConnectTestSnapshot()
        snapshot.phase = .negotiating
        for count in 0..<100 {
            snapshot.frames = count
            delivery.submit(snapshot, deliver: receive)
        }
        snapshot.phase = .streaming
        snapshot.frames = 0
        delivery.submit(snapshot, deliver: receive)
        snapshot.sentFrames = 1
        delivery.submit(snapshot, deliver: receive)
        snapshot.phase = .stopped
        delivery.submit(snapshot, deliver: receive)
        await flushUpdates()
        XCTAssertEqual(received.map { $0.0 }, [.negotiating, .negotiating, .streaming, .streaming, .stopped])
        XCTAssertEqual(received.map { $0.1 }, [0, 99, 0, 0, 0])
    }

    @MainActor func testStreamingBurstsPreserveWriteAndReconnectBoundaries() async {
        var received: [(EasyConnectTestPhase, Int)] = []
        let receive: @MainActor @Sendable (EasyConnectTestSnapshot) -> Void = {
            received.append(($0.phase, $0.sentFrames))
        }
        for _ in 0..<2 {
            let delivery = MirrorSnapshotDelivery(mirror: true)
            var snapshot = EasyConnectTestSnapshot()
            snapshot.phase = .streaming
            for count in Array(repeating: 0, count: 100) + Array(repeating: 1, count: 100) + Array(2...100) {
                snapshot.sentFrames = count
                delivery.submit(snapshot, deliver: receive)
            }
            snapshot.phase = .failed
            delivery.submit(snapshot, deliver: receive)
        }
        await flushUpdates()
        XCTAssertEqual(received.map { $0.1 }, [0, 0, 1, 100, 100, 0, 0, 1, 100, 100])
        XCTAssertEqual(received.map { $0.0 }, [.streaming, .streaming, .streaming, .streaming, .failed,
                                               .streaming, .streaming, .streaming, .streaming, .failed])
    }

    @MainActor func testMirrorDeliveryBoundsStreamingWithoutDroppingBoundaries() async {
        for mirror in [true, false] {
            let delivery = MirrorSnapshotDelivery(mirror: mirror)
            var received: [(EasyConnectTestPhase, Int)] = []
            let receive: @MainActor @Sendable (EasyConnectTestSnapshot) -> Void = {
                received.append(($0.phase, $0.sentFrames))
            }
            var snapshot = EasyConnectTestSnapshot()
            snapshot.phase = .streaming
            for count in 1...100 {
                snapshot.sentFrames = count
                delivery.submit(snapshot, deliver: receive)
            }
            snapshot.phase = .failed
            delivery.submit(snapshot, deliver: receive)
            await flushUpdates()
            XCTAssertEqual(received.map { $0.1 }, mirror ? [1, 100, 100] : Array(1...100) + [100])
            XCTAssertEqual(received.last?.0, .failed)
            XCTAssertTrue(received.dropLast().allSatisfy { $0.0 == .streaming })
        }
    }

    @MainActor func testRecoverySettingDoesNotRestartVerifiedWiFi() {
        let h = Harness()
        h.model.endpointInput = ""
        h.checkingStarted()
        XCTAssertEqual(h.model.phase, .associated)
        XCTAssertFalse(h.model.busy)
        let calls = [h.joining.configuredCallbacks.count, h.joining.applyCalls.count,
                     h.joining.applyCallbacks.count, h.joining.associationCallbacks.count,
                     h.joining.removals.count, h.endpoint.starts.count, h.endpoint.discoveries.count,
                     h.endpoint.completions.count, h.endpoint.cancellations]
        for enabled in [true, false, true] {
            h.model.setAutoRecover(enabled)
            XCTAssertEqual(h.model.autoRecover, enabled)
            XCTAssertEqual(h.model.phase, .associated)
            XCTAssertFalse(h.model.busy)
            XCTAssertEqual([h.joining.configuredCallbacks.count, h.joining.applyCalls.count,
                            h.joining.applyCallbacks.count, h.joining.associationCallbacks.count,
                            h.joining.removals.count, h.endpoint.starts.count, h.endpoint.discoveries.count,
                            h.endpoint.completions.count, h.endpoint.cancellations], calls)
        }
    }

    @MainActor func testMirrorConsentTimingUsesFirstEventsAndResets() async throws {
        let joining = FakeJoining(), checking = FakeEndpoint(), clock = FakeClock()
        var now: TimeInterval = 100
        var update: (@Sendable (EasyConnectTestSnapshot) -> Void)?
        let model = WiFiConnectionModel(joining: joining, checking: checking, schedule: clock.schedule,
                                        uptime: { now }, startPattern: { _, callback in
            update = callback
            return {}
        })
        model.displaySelected()
        model.importPairing(syntheticQR)
        let frames = try XCTUnwrap(model.requestMirror {})
        XCTAssertNil(model.report?.consentToDisplayMS)
        model.displaySelected()
        now = 101
        model.displaySelected()
        var buffer: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(nil, 32, 32, kCVPixelFormatType_32BGRA, nil, &buffer), kCVReturnSuccess)
        frames.offer(try XCTUnwrap(buffer), time: .zero, layout: CaptureImageLayout())
        model.displayReady(frames)
        XCTAssertEqual(model.report?.consentToDisplayMS, 1000)
        XCTAssertNil(model.report?.consentToTransportMS)
        joining.associated()
        checking.discoveries[0]()
        checking.completions[0](.service(testService))
        now = 102
        joining.associated()
        XCTAssertEqual(model.report?.consentToTransportMS, 2000)
        var snapshot = EasyConnectTestSnapshot()
        snapshot.phase = .streaming
        snapshot.sentFrames = 1
        snapshot.firstVideoWriteUptime = 103
        now = 103.75 // Delay on the main actor must not inflate the write time.
        try XCTUnwrap(update)(snapshot)
        await flushUpdates()
        XCTAssertEqual(model.report?.consentToVideoWriteMS, 3000)
        now = 104
        snapshot.sentFrames = 2
        try XCTUnwrap(update)(snapshot)
        await flushUpdates()
        XCTAssertEqual(model.report?.consentToVideoWriteMS, 3000)
        snapshot.phase = .completed
        try XCTUnwrap(update)(snapshot)
        await flushUpdates()
        XCTAssertNotNil(model.requestMirror {})
        XCTAssertFalse(model.displayWasSelected)
        XCTAssertNil(model.report?.consentToDisplayMS)
        XCTAssertNil(model.report?.consentToTransportMS)
        XCTAssertNil(model.report?.consentToVideoWriteMS)
        model.stop()
    }

    @MainActor func testDurationLocksDuringConsentAndCanChangeAfterStop() throws {
        let h = Harness()
        h.model.endpointInput = ""
        XCTAssertEqual(h.model.mirrorDuration, .manual)
        h.model.selectMirrorDuration(.thirty)
        let frames = try XCTUnwrap(h.model.requestMirror {})
        h.model.selectMirrorDuration(.five)
        XCTAssertEqual(h.model.mirrorDuration, .thirty)
        h.model.displayEnded(frames)
        h.model.selectMirrorDuration(.fifteen)
        XCTAssertEqual(h.model.mirrorDuration, .fifteen)
    }

    func testVideoWindowAndDrainAreRelativeToFirstFrameForEveryPreset() throws {
        let first = DispatchTime(uptimeNanoseconds: 91_000_000_000)
        let frames = DashboardFrames()
        let presets: [(MirrorDuration, Int)] = [(.one, 60), (.five, 300), (.fifteen, 900), (.thirty, 1800)]
        XCTAssertEqual(MirrorDuration.allCases, [.manual] + presets.map { $0.0 })
        let continuity = MirrorContinuity()
        let manual = try EasyConnectTestConfiguration(dashboardService: testService, display: frames,
            duration: .manual, continuity: continuity)
        XCTAssertEqual(manual.videoDeadlines(from: first).stop, .distantFuture)
        XCTAssertEqual(manual.videoDeadlines(from: first).drain, .distantFuture)
        XCTAssertNil(continuity.deadline)
        XCTAssertEqual(SessionCount.adding(Int.max - 1, 2), Int.max)
        XCTAssertEqual(SessionCount.adding(10, 20), 30)
        for (preset, seconds) in presets {
            let config = try EasyConnectTestConfiguration(dashboardService: testService, display: frames,
                                                          duration: preset)
            let deadlines = config.videoDeadlines(from: first)
            XCTAssertEqual(deadlines.stop, first + .seconds(seconds))
            XCTAssertEqual(deadlines.drain, first + .seconds(seconds + 5))
        }
        let pattern = try EasyConnectTestConfiguration(dashboardService: testService, duration: .thirty)
        XCTAssertEqual(pattern.videoDeadlines(from: first).stop, first + .seconds(10))
        let fixture = try EasyConnectTestConfiguration(host: "127.0.0.1", scope: .loopback,
                                                       profile: .dashboard, fixtureDisplay: frames)
        XCTAssertEqual(fixture.videoDeadlines(from: first).stop, first + .seconds(10))
        let endurance = try EasyConnectTestConfiguration(host: "127.0.0.1", scope: .loopback,
            profile: .dashboard, fixtureDisplay: frames, fixtureDuration: .thirty)
        XCTAssertEqual(endurance.videoDeadlines(from: first).stop, first + .seconds(1800))
        XCTAssertThrowsError(try EasyConnectTestConfiguration(host: "192.168.50.2", profile: .dashboard,
            fixtureDisplay: frames, fixtureDuration: .thirty))
        XCTAssertThrowsError(try EasyConnectTestConfiguration(host: "127.0.0.1", scope: .loopback,
            profile: .dashboard, fixtureDuration: .thirty))
    }

    @MainActor func testFreshJoinCountsPickerTimeAndRechecksWiFiAfterWait() throws {
        for scenario in ["wait", "stop", "background", "longPicker", "alreadyAssociated"] {
            let joining = FakeJoining(), checking = FakeEndpoint(), clock = FakeClock()
            var now: TimeInterval = 100
            let model = WiFiConnectionModel(joining: joining, checking: checking,
                                            schedule: clock.schedule, uptime: { now })
            model.importPairing(syntheticQR)
            model.connect()
            joining.configured()
            joining.applied(scenario == "alreadyAssociated" ? .alreadyAssociated : .applied)
            joining.associated()
            let frames = try XCTUnwrap(model.requestMirror {})
            var buffer: CVPixelBuffer?
            XCTAssertEqual(CVPixelBufferCreate(nil, 32, 32, kCVPixelFormatType_32BGRA, nil, &buffer), kCVReturnSuccess)
            frames.offer(try XCTUnwrap(buffer), time: .zero, layout: CaptureImageLayout())
            now += scenario == "longPicker" ? 7 : 2
            model.displayReady(frames)
            if scenario != "longPicker" && scenario != "alreadyAssociated" {
                XCTAssertEqual(model.phase, .settling)
                XCTAssertTrue(joining.associationCallbacks.isEmpty)
                XCTAssertTrue(checking.starts.isEmpty)
                let wait = try XCTUnwrap(clock.jobs.last)
                XCTAssertEqual(wait.seconds, 3)
                if scenario == "stop" || scenario == "background" {
                    if scenario == "stop" { model.stop() } else { model.setForeground(false) }
                    XCTAssertTrue(wait.cancelled)
                    wait.action()
                    XCTAssertFalse(frames.active)
                    XCTAssertTrue(joining.associationCallbacks.isEmpty)
                    XCTAssertEqual(model.phase, .stopped)
                    continue
                }
                clock.fire(3)
            }
            XCTAssertEqual(model.phase, .association)
            guard joining.associationCallbacks.count == 1 else { return XCTFail("Expected fresh SSID check") }
            joining.associated()
            XCTAssertEqual(checking.starts.count, 1)
            model.stop()
        }
    }

    func testAPAdvertisedWithP2PUsesOnlyOrdinaryAPAndPersistentProfile() throws {
        for action in [1, 2, 3, 9, 10, 67, 75] {
            let input = syntheticQR.replacingOccurrences(of: "action=9", with: "action=\(action)")
            let plan = try WiFiJoinPlan(pairing: PairingConfiguration.parse(input))
            XCTAssertEqual(plan.ssid, "SYNTHETIC-AP")
            XCTAssertFalse(plan.joinOnce)
            XCTAssertEqual(plan.authentication, "wpa2-psk")
        }
    }

    func testMissingUnknownP2POnlyAndPhoneHotspotModesFailClosed() {
        for action in ["", "&action=0", "&action=8", "&action=64", "&action=128", "&action=129", "&action=4", "&action=257"] {
            let input = syntheticQR.replacingOccurrences(of: "&action=9", with: action)
            XCTAssertThrowsError(try WiFiJoinPlan(pairing: PairingConfiguration.parse(input)))
        }
    }

    func testAuthenticationIsExplicitAndUnsupportedSecurityIsNeverDowngraded() throws {
        for auth in ["wpa-psk", "WPA2-PSK"] {
            let input = syntheticQR.replacingOccurrences(of: "wpa2-psk", with: auth)
            XCTAssertNoThrow(try WiFiJoinPlan(pairing: PairingConfiguration.parse(input)))
        }
        for auth in ["", "wep", "open", "wpa3-sae", "wpa2-eap", "wpa2-psk%20"] {
            let input = syntheticQR.replacingOccurrences(of: "wpa2-psk", with: auth)
            XCTAssertThrowsError(try WiFiJoinPlan(pairing: PairingConfiguration.parse(input)))
        }
        XCTAssertThrowsError(try WiFiJoinPlan(pairing: PairingConfiguration.parse(
            syntheticQR.replacingOccurrences(of: "&auth=wpa2-psk", with: ""))))
    }

    @MainActor func testExplicitPSKSpellingsUseSamePolicyAndRequireManualJoin() throws {
        for (input, expected) in [("WPA_PSK", "wpa-psk"), ("WPAPSK", "wpa-psk"), ("WPA+PSK", "wpa-psk"),
                                  ("WPA2_PSK", "wpa2-psk"), ("WPA2PSK", "wpa2-psk"), ("WPA2%20PSK", "wpa2-psk")] {
            let qr = syntheticQR.replacingOccurrences(of: "wpa2-psk", with: input)
            let h = Harness(qr: qr)
            XCTAssertTrue(h.model.canConnect)
            XCTAssertNil(h.model.authenticationHint)
            XCTAssertTrue(h.joining.configuredCallbacks.isEmpty)
            let plan = try WiFiJoinPlan(payload: qr)
            XCTAssertEqual(plan.authentication, expected)
            XCTAssertEqual(plan.passphrase, "fixture-only-0001")
        }
    }

    @MainActor func test450NKWPALabelUsesValidatedPersonalPlanOnlyOnExplicitJoin() throws {
        let qr = syntheticQR.replacingOccurrences(of: "wpa2-psk", with: "WPA")
        let h = Harness(qr: qr)
        XCTAssertNil(h.model.issue)
        XCTAssertNil(h.model.authenticationHint)
        XCTAssertEqual(h.model.phase, .idle)
        XCTAssertTrue(h.joining.configuredCallbacks.isEmpty)
        XCTAssertTrue(h.joining.applyCalls.isEmpty)
        XCTAssertTrue(h.endpoint.starts.isEmpty)
        let plan = try WiFiJoinPlan(payload: qr)
        XCTAssertEqual(plan.authentication, "wpa-psk")
        XCTAssertEqual(plan.passphrase, "fixture-only-0001")
        h.joiningStarted()
        XCTAssertEqual(h.joining.applyCalls.first?.authentication, "wpa-psk")
        XCTAssertTrue(h.endpoint.starts.isEmpty)
    }

    @MainActor func testBareWPADoesNotBypassJoinRequirements() {
        let qr = syntheticQR.replacingOccurrences(of: "wpa2-psk", with: "wPa")
        for (from, to, expected) in [("fixture-only-0001", "short", WiFiProbeIssue.invalidPassphrase),
                                     ("&pwd=fixture-only-0001", "", .invalidPairing),
                                     ("action=9", "action=8", .unsupportedMode),
                                     ("wPa", "WPA-EAP", .unsupportedAuthentication),
                                     ("wPa", "WPA%20", .unsupportedAuthentication)] {
            let h = Harness(qr: qr.replacingOccurrences(of: from, with: to))
            XCTAssertEqual(h.model.issue, expected)
            XCTAssertFalse(h.model.canConnect)
            h.model.connect()
            XCTAssertTrue(h.joining.configuredCallbacks.isEmpty)
            XCTAssertTrue(h.joining.applyCalls.isEmpty)
        }
    }

    @MainActor func testUnsupportedAuthenticationHintsAreBoundedAndNeverJoin() {
        let h = Harness()
        for (input, expected) in [("WPA2", "WPA2"), ("3", "Code 3"), ("WPA2-EAP", "WPA2-EAP"),
                                  ("wpa2-psk%20", "Extra whitespace"), ("fixture-only-0001", "Unknown format (17 bytes)"),
                                  ("12345678", "Unknown format (8 bytes)")] {
            h.model.importPairing(syntheticQR.replacingOccurrences(of: "wpa2-psk", with: input))
            XCTAssertEqual(h.model.authenticationHint, expected)
            XCTAssertEqual(h.model.issue, .unsupportedAuthentication)
            XCTAssertNil(h.model.pairedSSID)
            XCTAssertFalse(h.model.canConnect)
            h.model.connect()
            XCTAssertTrue(h.joining.configuredCallbacks.isEmpty)
            XCTAssertTrue(h.joining.applyCalls.isEmpty)
            XCTAssertTrue(h.endpoint.starts.isEmpty)
        }
        h.model.clearPairing()
        XCTAssertNil(h.model.authenticationHint)
        h.model.importPairing(syntheticQR.replacingOccurrences(of: "wpa2-psk", with: "WPA2"))
        XCTAssertEqual(h.model.authenticationHint, "WPA2")
        h.model.importPairing(syntheticQR)
        XCTAssertNil(h.model.authenticationHint)
        XCTAssertTrue(h.model.canConnect)
    }

    func testPassphraseBoundariesAndExactSpacesArePreserved() throws {
        for password in ["12345678", String(repeating: "x", count: 63), "%20secret%20%20"] {
            let input = syntheticQR.replacingOccurrences(of: "fixture-only-0001", with: password)
            XCTAssertNoThrow(try WiFiJoinPlan(pairing: PairingConfiguration.parse(input)))
        }
        for password in ["1234567", String(repeating: "a", count: 64), String(repeating: "z", count: 64), String(repeating: "a", count: 65), "1234567%00", "1234567%0A", "1234567%C3%A9"] {
            let input = syntheticQR.replacingOccurrences(of: "fixture-only-0001", with: password)
            XCTAssertThrowsError(try WiFiJoinPlan(pairing: PairingConfiguration.parse(input)))
        }
        let plan = try WiFiJoinPlan(pairing: PairingConfiguration.parse(
            syntheticQR.replacingOccurrences(of: "fixture-only-0001", with: "%20secret%20%20")))
        XCTAssertEqual(plan.passphrase, " secret  ")
    }

    func testExplicitCanonicalPrivateEndpointAndRedaction() throws {
        for host in ["10.1.2.3", "172.16.2.3", "172.31.2.3", "192.168.50.2"] {
            let endpoint = try WiFiProbeEndpoint(host: host)
            XCTAssertEqual(endpoint.port, 10930)
            XCTAssertFalse(String(describing: endpoint).contains(host))
        }
        for host in ["", "example.com", "127.0.0.1", "8.8.8.8", "169.254.1.2", "::1", "172.32.1.2",
                     "192.168.1.0", "192.168.1.255", "010.1.2.3", "+10.1.2.3", "10.1.2.3 ", "10.1.2", "10.1.2.256"] {
            XCTAssertThrowsError(try WiFiProbeEndpoint(host: host))
        }
        XCTAssertThrowsError(try WiFiProbeEndpoint(host: "10.1.2.3", port: 0))
        let plan = try WiFiJoinPlan(pairing: PairingConfiguration.parse(syntheticQR))
        for text in [String(describing: plan), String(reflecting: plan)] {
            XCTAssertFalse(text.contains(plan.ssid)); XCTAssertFalse(text.contains(plan.passphrase))
        }
    }

    @MainActor func testImportAndEndpointEditingNeverStartNetworking() {
        let h = Harness()
        XCTAssertTrue(h.model.canConnect); XCTAssertFalse(h.model.busy)
        XCTAssertTrue(h.joining.configuredCallbacks.isEmpty)
        XCTAssertTrue(h.joining.applyCalls.isEmpty); XCTAssertTrue(h.endpoint.starts.isEmpty)
        h.model.clearPairing(); XCTAssertFalse(h.model.canConnect)
    }

    @MainActor func testInvalidImportClearsPreviousPairingAndSanitizesError() {
        let h = Harness()
        h.model.importPairing("credential-bearing-invalid-input")
        XCTAssertFalse(h.model.hasPairing); XCTAssertNil(h.model.pairedSSID)
        XCTAssertEqual(h.model.issue, .invalidPairing)
        XCTAssertFalse(h.model.issue!.rawValue.contains("credential"))
        h.model.importPairing(syntheticQR.replacingOccurrences(of: "action=9", with: "action=8"))
        XCTAssertEqual(h.model.issue, .unsupportedMode)
    }

    @MainActor func testImportRejectsSSIDNormalizationBeforeNetworking() throws {
        for ssid in ["%20SYNTHETIC-AP%20", "+SYNTHETIC-AP", "SYNTHETIC-AP+",
                     "%09SYNTHETIC-AP", "SYNTHETIC-AP%0A", "%C2%A0SYNTHETIC-AP",
                     "SYNTHETIC-AP&SSID=%20ALTERED%20"] {
            let input = syntheticQR.replacingOccurrences(of: "ssid=SYNTHETIC-AP", with: "ssid=\(ssid)")
            // Retain the legacy parser's behavior; only native joining must reject its normalization.
            XCTAssertNoThrow(try PairingConfiguration.parse(input))
            let h = Harness(); h.model.importPairing(input); h.model.connect()
            XCTAssertFalse(h.model.hasPairing); XCTAssertNil(h.model.pairedSSID)
            XCTAssertEqual(h.model.issue, .invalidPairing)
            XCTAssertTrue(h.joining.configuredCallbacks.isEmpty)
            XCTAssertTrue(h.joining.applyCalls.isEmpty); XCTAssertTrue(h.endpoint.starts.isEmpty)
        }
    }

    @MainActor func testImportPreservesInternalWhitespaceLiteralPlusAndLastSSIDBytes() {
        for (ssid, expected) in [("SYNTHETIC%20AP", "SYNTHETIC AP"), ("SYNTHETIC+AP", "SYNTHETIC AP"),
                                 ("%2BSYNTHETIC-AP%2B", "+SYNTHETIC-AP+"),
                                 ("%20OLD%20&%73sid=SYNTHETIC-AP", "SYNTHETIC-AP") ] {
            let input = syntheticQR.replacingOccurrences(of: "ssid=SYNTHETIC-AP", with: "ssid=\(ssid)")
            let h = Harness(qr: input)
            XCTAssertTrue(h.model.hasPairing)
            XCTAssertTrue(h.model.pairedSSID?.utf8.elementsEqual(expected.utf8) == true)
            XCTAssertTrue(h.joining.applyCalls.isEmpty); XCTAssertTrue(h.endpoint.starts.isEmpty)
        }
    }

    @MainActor func testMirrorCancellationRequiresFreshConsentAndNoNetworkBeforeFrame() throws {
        let h = Harness()
        XCTAssertNil(h.model.requestMirror(endSharing: {}))
        h.model.endpointInput = ""
        var ends = 0
        let first = try XCTUnwrap(h.model.requestMirror { ends += 1 })
        h.model.displayReady(first)
        XCTAssertTrue(h.joining.associationCallbacks.isEmpty)
        h.model.displayEnded(first)
        XCTAssertFalse(first.active)
        XCTAssertFalse(h.model.busy)
        XCTAssertEqual(ends, 1)
        let second = try XCTUnwrap(h.model.requestMirror { ends += 1 })
        h.model.displayEnded(first)
        XCTAssertTrue(h.model.busy)
        h.model.setForeground(false)
        XCTAssertFalse(second.active)
        XCTAssertEqual(ends, 2)
        XCTAssertTrue(h.endpoint.starts.isEmpty)
    }

    @MainActor func testLiveMirrorKeepsStreamingOnlyAfterConsentAndStopsFromEitherSide() async throws {
        for (systemStop, wroteVideo) in [(true, true), (false, true), (true, false)] {
            let joining = FakeJoining(), checking = FakeEndpoint()
            var finish: (@Sendable (EasyConnectTestSnapshot) -> Void)?
            var ended = 0
            let model = WiFiConnectionModel(joining: joining, checking: checking, startPattern: { config, update in
                XCTAssertTrue(config.display?.hasFrame == true)
                XCTAssertEqual(config.mirrorDuration, .thirty)
                finish = update
                var started = EasyConnectTestSnapshot()
                started.phase = .streaming
                started.frames = 2
                update(started)
                return {
                    var stopped = EasyConnectTestSnapshot()
                    stopped.phase = .stopped
                    update(stopped)
                }
            })
            model.importPairing(syntheticQR)
            model.selectMirrorDuration(.thirty)
            let frames = try XCTUnwrap(model.requestMirror { ended += 1 })
            var buffer: CVPixelBuffer?
            XCTAssertEqual(CVPixelBufferCreate(nil, 32, 32, kCVPixelFormatType_32BGRA, nil, &buffer), kCVReturnSuccess)
            frames.offer(try XCTUnwrap(buffer), time: .zero, layout: CaptureImageLayout())
            model.displayReady(frames)
            joining.associated()
            checking.discoveries[0]()
            checking.completions[0](.service(testService))
            XCTAssertNil(finish)
            joining.associated()
            await flushUpdates()
            XCTAssertEqual(model.patternSnapshot?.phase, .streaming)
            XCTAssertEqual(model.patternSnapshot?.sentFrames, 0)
            if wroteVideo {
                var written = EasyConnectTestSnapshot()
                written.phase = .streaming
                written.frames = 2
                written.sentFrames = 1
                finish?(written)
                await flushUpdates()
                XCTAssertEqual(model.patternSnapshot?.sentFrames, 1)
            }
            model.setForeground(false)
            if !wroteVideo {
                await flushUpdates()
                XCTAssertEqual(ended, 1)
                XCTAssertFalse(frames.active)
                XCTAssertFalse(model.busy)
                XCTAssertEqual(model.phase, .stopped)
                continue
            }
            XCTAssertTrue(frames.active)
            XCTAssertTrue(model.busy)
            if systemStop { model.displayEnded(frames) }
            else {
                var terminal = EasyConnectTestSnapshot()
                terminal.phase = .completed
                finish?(terminal)
            }
            for _ in 0..<50 where model.busy { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertEqual(ended, 1)
            XCTAssertFalse(frames.active)
            XCTAssertFalse(model.busy)
            XCTAssertEqual(model.phase, systemStop ? .stopped : .completed)
        }
    }

    @MainActor func testDashboardRequiresFreshResolutionAndMatchingNetwork() throws {
        for changed in [true, false] {
            let h = Harness()
            h.model.startDashboardPattern()
            XCTAssertFalse(h.model.busy, "Manual addresses cannot start a dashboard test")
            h.model.endpointInput = ""
            h.model.startDashboardPattern()
            h.joining.associated()
            h.endpoint.discoveries[0]()
            h.endpoint.completions[0](changed ? .service(testService) : .reachable)
            h.joining.associated(changed ? "OTHER" : "SYNTHETIC-AP")
            XCTAssertEqual(h.model.issue, changed ? .differentNetwork : .unresolved)
            XCTAssertNil(h.model.patternSnapshot)
            XCTAssertFalse(h.model.busy)
        }
    }

    @MainActor func testOnlyExplicitPatternUsesDiscoveredServiceAndBackgroundStopsIt() async throws {
        let joining = FakeJoining(), checking = FakeEndpoint()
        var stopped = false
        var starts = 0
        let model = WiFiConnectionModel(joining: joining, checking: checking, startPattern: { configuration, update in
            starts += 1
            XCTAssertEqual(configuration.profile, .dashboard)
            XCTAssertEqual(configuration.scope, .wifi)
            XCTAssertEqual(configuration.wakeEndpoint, testService)
            XCTAssertEqual(configuration.callbackPorts, [10922, 10921, 10920])
            return {
                stopped = true
                var terminal = EasyConnectTransport.EasyConnectTestSnapshot()
                terminal.phase = .stopped
                update(terminal)
            }
        })
        model.importPairing(syntheticQR)
        for index in 0...1 {
            if index == 0 { model.findDashboard() } else { model.startDashboardPattern() }
            joining.associated()
            checking.discoveries[index]()
            if index == 1 {
                guard case .dashboard = checking.starts[index] else { return XCTFail("Unexpected TCP probe") }
            }
            checking.completions[index](index == 0 ? .reachable : .service(testService))
            XCTAssertEqual(starts, 0)
            joining.associated()
            XCTAssertEqual(starts, index)
        }
        XCTAssertTrue(model.busy)
        model.setForeground(false)
        XCTAssertTrue(stopped)
        XCTAssertTrue(model.busy)
        XCTAssertFalse(model.canStop)
        for _ in 0..<50 where model.busy { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(model.busy)
        XCTAssertEqual(model.phase, .stopped)
        XCTAssertTrue(joining.applyCalls.isEmpty)
    }

    @MainActor func testDiscoveryUsesExistingNetworkAndRechecksAfterTCP() {
        XCTAssertEqual(AppleWiFiEndpointCheck.serviceType, "_EasyConn._tcp")
        for final in ["SYNTHETIC-AP", "OTHER"] {
            let h = Harness()
            h.model.endpointInput = ""
            h.model.findDashboard()
            XCTAssertTrue(h.joining.applyCalls.isEmpty)
            XCTAssertTrue(h.endpoint.starts.isEmpty)
            h.joining.associated()
            guard case .easyConnect = h.endpoint.starts.first else { return XCTFail("Expected Bonjour") }
            XCTAssertEqual(h.model.phase, .browsing)
            h.endpoint.discoveries[0]()
            XCTAssertEqual(h.model.phase, .endpoint)
            h.endpoint.completions[0](.reachable)
            XCTAssertEqual(h.model.phase, .confirming)
            h.joining.associated(final)
            XCTAssertEqual(h.model.phase, final == "OTHER" ? .failed : .reachable)
            XCTAssertFalse(h.model.busy)
        }
    }

    @MainActor func testDiscoveryTimeoutAndStopSuppressLateCallbacks() {
        for timeout in [true, false] {
            let h = Harness()
            h.model.findDashboard(); h.joining.associated()
            if timeout { h.clock.fire(12) } else { h.model.setForeground(false) }
            h.endpoint.discoveries[0](); h.endpoint.completions[0](.reachable)
            XCTAssertEqual(h.model.phase, timeout ? .failed : .stopped)
            XCTAssertEqual(h.model.issue, timeout ? .discoveryTimeout : nil)
            XCTAssertFalse(h.model.busy)
            XCTAssertTrue(h.joining.associationCallbacks.isEmpty)
        }
    }

    @MainActor func testDiscoveryRejectsWrongNetworkAndReportsDistinctFailures() {
        let h = Harness()
        h.model.findDashboard(); h.joining.associated("OTHER"); h.clock.fire(30)
        XCTAssertTrue(h.endpoint.starts.isEmpty)
        for (outcome, issue): (WiFiEndpointOutcome, WiFiProbeIssue) in [
            (.multipleServices, .multipleServices), (.browseFailed, .browseFailed),
            (.localNetworkDenied, .localNetworkDenied), (.reachable, .browseFailed)
        ] {
            h.model.findDashboard(); h.joining.associated()
            h.endpoint.completions.last?(outcome)
            XCTAssertEqual(h.model.issue, issue)
        }
        h.model.findDashboard(); h.joining.associated()
        h.endpoint.discoveries.last?(); h.clock.fire(10)
        XCTAssertEqual(h.model.issue, .endpointTimeout)
    }

    @MainActor func testVerifyExistingConnectionDoesNotApplyClaimOrProbe() {
        let h = Harness()
        h.model.verifyCurrentWiFi()
        XCTAssertEqual(h.model.phase, .association)
        h.model.connect()
        h.joining.associated()
        XCTAssertEqual(h.model.phase, .associated)
        XCTAssertFalse(h.model.busy)
        XCTAssertFalse(h.model.canForget)
        XCTAssertTrue(h.joining.configuredCallbacks.isEmpty)
        XCTAssertTrue(h.joining.applyCalls.isEmpty)
        XCTAssertTrue(h.endpoint.starts.isEmpty)
    }

    @MainActor func testVerifyTimeoutAndBackgroundIgnoreLateSSID() {
        let h = Harness()
        h.model.verifyCurrentWiFi()
        h.clock.fire(30)
        XCTAssertEqual(h.model.issue, .associationUnavailable)
        XCTAssertTrue(h.model.canVerify)
        h.model.verifyCurrentWiFi()
        h.joining.associated()
        XCTAssertEqual(h.model.phase, .association)
        h.model.setForeground(false)
        h.joining.associated()
        XCTAssertEqual(h.model.phase, .stopped)
        XCTAssertFalse(h.model.canVerify)
        XCTAssertTrue(h.endpoint.starts.isEmpty)
    }

    @MainActor func testVerifyCannotOverlapAnUnresolvedJoin() {
        let h = Harness()
        h.joiningStarted()
        h.clock.fire(90)
        h.model.verifyCurrentWiFi()
        XCTAssertTrue(h.joining.associationCallbacks.isEmpty)
        XCTAssertFalse(h.model.canVerify)
        h.joining.applied()
        XCTAssertTrue(h.model.canVerify)
        h.model.verifyCurrentWiFi()
        h.joining.associated()
        XCTAssertTrue(h.model.canForget)
        XCTAssertEqual(h.joining.applyCalls.count, 1)
    }

    @MainActor func testJoinOnlyPreservesFullQRNameAndEndsWithoutTCP() {
        let ssid = "DIRECT-go-SYNTHETIC-AP"
        let qr = syntheticQR.replacingOccurrences(of: "SYNTHETIC-AP", with: ssid)
            .replacingOccurrences(of: "wpa2-psk", with: "WPA")
        let h = Harness(qr: qr)
        h.model.endpointInput = ""
        XCTAssertTrue(h.model.joinOnly)
        XCTAssertTrue(h.model.canConnect)
        h.joiningStarted()
        XCTAssertEqual(h.joining.applyCalls.first?.ssid, ssid)
        h.joining.applied()
        XCTAssertEqual(h.model.phase, .association)
        h.joining.associated("SYNTHETIC-AP")
        XCTAssertEqual(h.model.issue, .differentNetwork)
        h.clock.fire(1)
        h.joining.associated(ssid)
        h.clock.jobs.forEach { $0.action() }
        XCTAssertEqual(h.model.phase, .associated)
        XCTAssertNil(h.model.issue)
        XCTAssertFalse(h.model.busy)
        XCTAssertTrue(h.model.canForget)
        XCTAssertTrue(h.endpoint.starts.isEmpty)
        h.joining.configurations = [ssid]
        h.model.forgetConfiguration()
        h.joining.configured()
        XCTAssertEqual(h.joining.removals, [ssid])
    }

    @MainActor func testJoinOnlyCannotPassAfterStopOrWithInvalidAddress() {
        let h = Harness()
        h.model.endpointInput = " "
        XCTAssertFalse(h.model.canConnect)
        h.model.connect()
        XCTAssertEqual(h.model.issue, .invalidEndpoint)
        XCTAssertTrue(h.joining.configuredCallbacks.isEmpty)
        h.model.endpointInput = ""
        h.joiningStarted()
        h.joining.applied()
        h.model.stop()
        h.joining.associated()
        XCTAssertEqual(h.model.phase, .stopped)
        XCTAssertTrue(h.endpoint.starts.isEmpty)
    }

    @MainActor func testApplySuccessIsNotAssociationOrReachability() {
        let h = Harness(); h.joiningStarted()
        XCTAssertEqual(h.model.phase, .joining)
        h.joining.applied()
        XCTAssertEqual(h.model.phase, .association); XCTAssertTrue(h.model.busy)
        XCTAssertTrue(h.model.ownsConfiguration); XCTAssertTrue(h.endpoint.starts.isEmpty)
        h.joining.associated()
        XCTAssertEqual(h.model.phase, .endpoint); XCTAssertTrue(h.model.busy)
        h.endpoint.completions[0](.reachable)
        XCTAssertEqual(h.model.phase, .confirming); XCTAssertTrue(h.model.busy)
        h.joining.associated()
        XCTAssertEqual(h.model.phase, .reachable); XCTAssertFalse(h.model.busy)
        XCTAssertTrue(h.model.canForget)
    }

    @MainActor func testMissingOrDifferentSSIDNeverOpensEndpoint() {
        for current: String? in [nil, "OTHER-SYNTHETIC-AP"] {
            let h = Harness(); h.joiningStarted(); h.joining.applied(); h.joining.associated(current)
            XCTAssertTrue(h.endpoint.starts.isEmpty)
            h.clock.fire(30)
            XCTAssertEqual(h.model.phase, .failed)
            XCTAssertEqual(h.model.issue, current == nil ? .associationUnavailable : .differentNetwork)
            h.clock.jobs.forEach { $0.action() }
            XCTAssertTrue(h.endpoint.starts.isEmpty)
        }
    }

    @MainActor func testAssociationCanRecoverInsideItsBoundedDeadline() {
        let h = Harness(); h.joiningStarted(); h.joining.applied(); h.joining.associated(nil)
        h.clock.fire(1); h.joining.associated()
        XCTAssertEqual(h.endpoint.starts.count, 1); XCTAssertNil(h.model.issue)
    }

    @MainActor func testStopDuringApplyHoldsAdmissionUntilLateResultSettles() {
        let h = Harness(); h.joiningStarted(); h.model.stop()
        XCTAssertEqual(h.model.phase, .awaitingSystem); XCTAssertTrue(h.model.busy)
        XCTAssertFalse(h.model.canConnect); XCTAssertFalse(h.model.canStop); XCTAssertFalse(h.model.canForget)
        h.model.connect(); h.model.importPairing(syntheticQR)
        XCTAssertEqual(h.joining.applyCalls.count, 1)
        h.joining.applied()
        XCTAssertEqual(h.model.phase, .stopped); XCTAssertFalse(h.model.busy)
        XCTAssertTrue(h.model.ownsConfiguration); XCTAssertTrue(h.model.canForget)
        XCTAssertTrue(h.joining.associationCallbacks.isEmpty); XCTAssertTrue(h.endpoint.starts.isEmpty)
    }

    @MainActor func testConsentDeadlineDoesNotAdmitOverlappingApply() {
        let h = Harness(); h.joiningStarted(); h.clock.fire(90)
        XCTAssertEqual(h.model.phase, .awaitingSystem); XCTAssertEqual(h.model.issue, .joinPending)
        XCTAssertTrue(h.model.busy); h.model.connect(); XCTAssertEqual(h.joining.applyCalls.count, 1)
        h.joining.applied(); XCTAssertEqual(h.model.phase, .stopped)
        XCTAssertTrue(h.endpoint.starts.isEmpty)
    }

    @MainActor func testStopBeforeApplyAndStalePreflightCallbackCannotJoin() {
        let h = Harness(); h.model.connect(); h.model.stop()
        h.model.connect()
        h.joining.configured() // Old attempt.
        XCTAssertTrue(h.joining.applyCalls.isEmpty)
        h.joining.configured(); XCTAssertEqual(h.joining.applyCalls.count, 1)
        h.model.stop(); h.joining.applied(.denied)
    }

    @MainActor func testPreflightDeadlineDiscardsLateQuery() {
        let h = Harness(); h.model.connect(); h.clock.fire(5); h.joining.configured()
        XCTAssertEqual(h.model.issue, .configurationTimeout); XCTAssertFalse(h.model.busy)
        XCTAssertTrue(h.joining.applyCalls.isEmpty)
    }

    @MainActor func testStopCancelsSocketAndLateCompletionCannotChangeNewAttempt() {
        let h = Harness(); h.checkingStarted(); let old = h.endpoint.completions[0]
        h.model.stop(); XCTAssertEqual(h.model.phase, .stopped)
        h.model.connect(); old(.reachable)
        XCTAssertEqual(h.model.phase, .preparing); XCTAssertTrue(h.model.busy)
        h.joining.configured(); h.model.stop(); h.joining.applied(.denied)
    }

    @MainActor func testBackgroundStopsProbeWithoutRemovingProfileOrRejoining() {
        let h = Harness(); h.checkingStarted(); h.model.setForeground(false)
        XCTAssertFalse(h.model.canConnect)
        XCTAssertEqual(h.model.phase, .stopped); XCTAssertTrue(h.joining.removals.isEmpty)
        var changes = 0
        let observation = h.model.objectWillChange.sink { changes += 1 }
        h.model.setForeground(true)
        XCTAssertEqual(changes, 1); XCTAssertTrue(h.model.canConnect)
        XCTAssertEqual(h.joining.applyCalls.count, 1); XCTAssertEqual(h.model.phase, .stopped)
        withExtendedLifetime(observation) {}
    }

    @MainActor func testBackgroundDuringApplyBlocksLateEndpointWork() {
        let h = Harness(); h.joiningStarted(); h.model.setForeground(false); h.joining.applied()
        XCTAssertEqual(h.model.phase, .stopped); XCTAssertFalse(h.model.busy)
        XCTAssertTrue(h.endpoint.starts.isEmpty); XCTAssertTrue(h.joining.associationCallbacks.isEmpty)
    }

    @MainActor func testDeniedInvalidUnauthorizedAndSystemFailureAreDistinctAndNoAutoRetry() {
        let cases: [(WiFiJoinOutcome, WiFiProbeIssue)] = [(.denied, .denied), (.invalidConfiguration, .joinFailed),
            (.unauthorized, .unauthorized), (.notForeground, .notForeground), (.pending, .systemPending), (.failed, .joinFailed)]
        for (outcome, issue) in cases {
            let h = Harness(); h.joiningStarted(); h.joining.applied(outcome)
            XCTAssertEqual(h.model.phase, .failed); XCTAssertEqual(h.model.issue, issue)
            XCTAssertFalse(h.model.busy); XCTAssertEqual(h.joining.applyCalls.count, 1)
            XCTAssertTrue(h.endpoint.starts.isEmpty)
        }
    }

    @MainActor func testEndpointFailuresAndDeadlineCannotClaimSuccess() {
        for (outcome, issue): (WiFiEndpointOutcome, WiFiProbeIssue) in [(.localNetworkDenied, .localNetworkDenied),
                (.unexpectedPath, .unexpectedPath), (.failed, .endpointFailed)] {
            let h = Harness(); h.checkingStarted(); h.endpoint.completions[0](outcome)
            XCTAssertEqual(h.model.phase, .failed); XCTAssertEqual(h.model.issue, issue)
        }
        let h = Harness(); h.checkingStarted(); h.clock.fire(10); h.endpoint.completions[0](.reachable)
        XCTAssertEqual(h.model.issue, .endpointTimeout); XCTAssertEqual(h.model.phase, .failed)
    }

    @MainActor func testAlreadyAssociatedManualNetworkDoesNotGrantRemovalOwnership() {
        let h = Harness(); h.joiningStarted(); h.joining.applied(.alreadyAssociated); h.joining.associated()
        h.endpoint.completions[0](.reachable)
        h.joining.associated()
        XCTAssertFalse(h.model.canForget); h.model.forgetConfiguration()
        XCTAssertTrue(h.joining.removals.isEmpty)
    }

    @MainActor func testExistingAppProfileCanBeRemovedButOnlyExactOwnedSSID() {
        let h = Harness(); h.joining.configurations = ["SYNTHETIC-AP", "UNRELATED-APP-PROFILE"]
        h.joiningStarted(); h.joining.applied(.alreadyAssociated); h.model.stop()
        XCTAssertTrue(h.model.canForget); XCTAssertFalse(h.model.canImport)
        h.model.forgetConfiguration(); h.joining.configured(); h.joining.configured()
        XCTAssertEqual(h.joining.removals, ["SYNTHETIC-AP"])
        XCTAssertEqual(h.joining.configurations, ["UNRELATED-APP-PROFILE"])
        XCTAssertEqual(h.model.phase, .removed); XCTAssertFalse(h.model.ownsConfiguration)
        XCTAssertTrue(h.model.canImport)
    }

    @MainActor func testRemovalMustBeConfirmedAndCannotEraseOwnershipOnFailure() {
        let h = Harness(); h.joiningStarted(); h.joining.applied(); h.model.stop()
        h.joining.removeWorks = false
        h.model.forgetConfiguration(); h.joining.configured(); h.joining.configured()
        XCTAssertEqual(h.model.issue, .removalPending); XCTAssertTrue(h.model.canForget)
        h.model.forgetConfiguration(); h.clock.fire(5); h.joining.configured()
        XCTAssertEqual(h.joining.removals.count, 1)
    }

    @MainActor func testUnavailableBackgroundAndInvalidEndpointCannotCallJoin() {
        let h = Harness(); h.joining.available = false; h.model.connect()
        XCTAssertEqual(h.model.issue, .unavailable)
        h.joining.available = true; h.model.setForeground(false); h.model.connect()
        XCTAssertEqual(h.model.issue, .notForeground)
        h.model.setForeground(true); h.model.endpointInput = "8.8.8.8"; h.model.connect()
        XCTAssertEqual(h.model.issue, .invalidEndpoint); XCTAssertTrue(h.joining.applyCalls.isEmpty)
    }

    @MainActor func testNativeSocketParametersRequireWiFiWithoutPeerToPeerOrDiscovery() {
        let parameters = AppleWiFiEndpointCheck.parameters()
        XCTAssertEqual(parameters.requiredInterfaceType, .wifi)
        XCTAssertFalse(parameters.includePeerToPeer)
        XCTAssertNil(parameters.requiredInterface)
    }

    @MainActor func testNetworkChangeDuringEndpointCheckCannotReportReachable() {
        for current: String? in [nil, "OTHER-SYNTHETIC-AP"] {
            let h = Harness(); h.checkingStarted(); h.endpoint.completions[0](.reachable)
            h.joining.associated(current)
            XCTAssertEqual(h.model.phase, .failed)
            XCTAssertEqual(h.model.issue, current == nil ? .associationUnavailable : .differentNetwork)
        }
    }

    @MainActor func testStopAndTimeoutDuringFinalSSIDConfirmationIgnoreLateSuccess() {
        for stop in [false, true] {
            let h = Harness(); h.checkingStarted(); h.endpoint.completions[0](.reachable)
            if stop { h.model.stop() } else { h.clock.fire(5) }
            h.joining.associated()
            XCTAssertEqual(h.model.phase, stop ? .stopped : .failed)
            XCTAssertFalse(h.model.busy)
        }
    }

    @MainActor func testSSIDComparisonUsesExactBytesNotUnicodeEquivalence() {
        let composed = "CAF\u{e9}"
        let decomposed = "CAFe\u{301}"
        XCTAssertEqual(composed, decomposed)
        let h = Harness(qr: syntheticQR.replacingOccurrences(of: "SYNTHETIC-AP", with: "CAF%C3%A9"))
        h.joining.configurations = [decomposed]
        h.joiningStarted(); h.joining.applied(.alreadyAssociated); h.joining.associated(decomposed)
        XCTAssertFalse(h.model.ownsConfiguration); XCTAssertTrue(h.endpoint.starts.isEmpty)
        h.clock.fire(30)
        XCTAssertEqual(h.model.issue, .differentNetwork)
    }
}

extension WiFiConnectionTests {
    func testDiagnosticSchemaAndValidation() throws {
        var report = MirrorReport()
        report.wakeMS = 1
        report.firstFrameMS = 2
        report.consentToDisplayMS = 3
        report.consentToTransportMS = 4
        report.consentToVideoWriteMS = 5
        report.lastInterruption = EasyConnectTestError.connectionLost.rawValue
        report.reason = WiFiProbeIssue.recoveryTimeout.rawValue
        report.failureStage = EasyConnectTestPhase.streaming.rawValue
        report.state = "Failed"
        let json = try XCTUnwrap(report.json)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let keys: Set<String> = ["schemaVersion", "durationSeconds", "captureFPS", "encodedFPS", "videoKbps",
            "capturedFrames", "replacedFrames", "encodedFrames", "sentFrames", "sentVideoBytes", "mediaStarts",
            "encoderResets", "queueDepth", "peakQueueDepth", "reconnectAttempts", "reconnects", "wakeMS",
            "firstFrameMS", "consentToDisplayMS", "consentToTransportMS", "consentToVideoWriteMS",
            "lastInterruption", "state", "reason", "failureStage", "thermal", "peakThermal"]
        XCTAssertEqual(Set(fields.keys), keys)
        XCTAssertEqual(fields["schemaVersion"] as? Int, 1)
        for state in ["Starting", "Reconnecting", "Idle", "Listening", "Connecting", "Negotiating",
                      "Streaming", "Completed", "Stopped", "Failed", "Stopping"] {
            report.state = state
            XCTAssertNotNil(report.json, state)
        }
        for issue in WiFiProbeIssue.allCases {
            report.reason = issue.rawValue
            XCTAssertNotNil(report.json)
        }
        report.reason = "stopped"
        XCTAssertNotNil(report.json)
        for key in [\MirrorReport.state, \.thermal, \.peakThermal] {
            var invalid = report
            invalid[keyPath: key] = "secret-token"
            XCTAssertNil(invalid.json)
        }
        let optionalKeys: [WritableKeyPath<MirrorReport, String?>] = [\.reason, \.failureStage, \.lastInterruption]
        for key in optionalKeys {
            var invalid = report
            invalid[keyPath: key] = "secret-token"
            XCTAssertNil(invalid.json)
        }
        for key in [\MirrorReport.durationSeconds, \.captureFPS, \.encodedFPS, \.videoKbps] {
            for value in [Double.nan, .infinity, -.infinity, -1] {
                var invalid = report
                invalid[keyPath: key] = value
                XCTAssertNil(invalid.json)
            }
        }
        report.sentFrames = -1
        XCTAssertNil(report.json)
        let empty = try XCTUnwrap(MirrorReport().json)
        let emptyFields = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(empty.utf8)) as? [String: Any])
        XCTAssertNil(emptyFields["reason"])
        XCTAssertNil(emptyFields["wakeMS"])
    }

    @MainActor func testClearDiagnosticsOnlyWhenIdle() throws {
        let h = Harness()
        h.model.endpointInput = ""
        let frames = try XCTUnwrap(h.model.requestMirror {})
        XCTAssertNotNil(h.model.report)
        h.model.clearDiagnostics()
        XCTAssertNotNil(h.model.report)
        XCTAssertTrue(frames.active)
        h.model.stop()
        XCTAssertFalse(h.model.busy)
        let stopped = try XCTUnwrap(h.model.report)
        XCTAssertEqual(stopped.state, "Stopped")
        XCTAssertEqual(stopped.reason, "stopped")
        let json = try XCTUnwrap(stopped.json)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(fields["state"] as? String, "Stopped")
        XCTAssertEqual(fields["reason"] as? String, "stopped")
        XCTAssertEqual(fields["sentFrames"] as? Int, 0)
        XCTAssertEqual(fields["encodedFrames"] as? Int, 0)
        h.model.clearDiagnostics()
        XCTAssertNil(h.model.report)
        XCTAssertTrue(h.model.hasPairing)
        XCTAssertEqual(h.model.pairedSSID, "SYNTHETIC-AP")
    }

    func testReportIncludesOnlyApprovedCountersAndFixedLabels() throws {
        var snapshot = EasyConnectTestSnapshot()
        snapshot.phase = .failed
        snapshot.failure = .connectionLost
        snapshot.detail = syntheticQR
        snapshot.lastCommand = "Private destination"
        snapshot.wakeProgress = "192.168.50.2"
        snapshot.format = "secret-token"
        snapshot.recentPXC = ["SYNTHETIC-AP"]
        snapshot.frames = 17
        snapshot.sentFrames = 16
        snapshot.sentVideoBytes = 2048
        snapshot.encoderResets = 1
        snapshot.peakQueueDepth = 3
        var report = MirrorReport()
        report.durationSeconds = 2
        report.sample(snapshot, previous: MirrorReport(), frames: nil, thermalState: .serious)
        report.sample(snapshot, previous: MirrorReport(), frames: nil, thermalState: .fair)
        XCTAssertEqual(report.encodedFPS, 8.5)
        XCTAssertEqual(report.videoKbps, 8.192, accuracy: 0.001)
        XCTAssertEqual(report.thermal, "Fair")
        XCTAssertEqual(report.peakThermal, "Serious")
        let json = try XCTUnwrap(report.json)
        let decoded = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(decoded["sentFrames"] as? Int, 16)
        XCTAssertEqual(decoded["reason"] as? String, "connectionLost")
        for secret in ["SYNTHETIC-AP", "fixture-only", "192.168", "Private destination", "secret-token"] {
            XCTAssertFalse(json.contains(secret))
        }
    }

    @MainActor func testRecoveryBoundariesAndFreshDiscovery() async throws {
        for variant in ["disabled", "stop", "timeout", "changed", "protocol", "resume", "lostAgain", "systemStop", "wrongSSID", "manualResume", "manualEarly"] {
            let manual = variant.hasPrefix("manual")
            let scenario = variant == "manualResume" ? "resume" : (variant == "manualEarly" ? "early" : variant)
            let joining = FakeJoining(), checking = FakeEndpoint(), clock = FakeClock()
            var callbacks: [@Sendable (EasyConnectTestSnapshot) -> Void] = []
            var ends = 0
            var now = 0.0
            let first = DispatchTime.now()
            let model = WiFiConnectionModel(joining: joining, checking: checking, schedule: clock.schedule,
                                            uptime: { now },
                                            startPattern: { configuration, callback in
                let start = callbacks.isEmpty ? first : first + 8
                XCTAssertEqual(configuration.videoDeadlines(from: start).stop, manual ? .distantFuture : first + 60)
                callbacks.append(callback)
                return {
                    var stopped = EasyConnectTestSnapshot()
                    stopped.phase = .stopped
                    callback(stopped)
                }
            })
            model.importPairing(syntheticQR)
            XCTAssertFalse(model.autoRecover)
            if !manual { model.selectMirrorDuration(.one) }
            model.setAutoRecover(scenario != "disabled")
            let frames = try XCTUnwrap(model.requestMirror { ends += 1 })
            var buffer: CVPixelBuffer?
            XCTAssertEqual(CVPixelBufferCreate(nil, 32, 32, kCVPixelFormatType_32BGRA, nil, &buffer), kCVReturnSuccess)
            frames.offer(try XCTUnwrap(buffer), time: .zero, layout: CaptureImageLayout())
            model.displayReady(frames)
            joining.associated()
            checking.discoveries[0]()
            checking.completions[0](.service(testService))
            joining.associated()
            let old = try XCTUnwrap(callbacks.first)
            var stream = EasyConnectTestSnapshot()
            stream.phase = .streaming
            stream.frames = 12
            stream.sentFrames = 11
            stream.sentVideoBytes = 1100
            old(stream)
            await flushUpdates()
            model.setForeground(false)
            var lost = stream
            lost.phase = .failed
            if scenario == "early" { lost.frames = 0; lost.sentFrames = 0; lost.sentVideoBytes = 0 }
            lost.failure = scenario == "protocol" ? .protocolViolation : .connectionLost
            old(lost)
            await flushUpdates()
            if scenario == "disabled" || scenario == "protocol" || scenario == "early" {
                XCTAssertFalse(model.busy)
                XCTAssertEqual(ends, 1)
                XCTAssertEqual(model.report?.reconnectAttempts, 0)
                continue
            }
            XCTAssertTrue(frames.active)
            XCTAssertEqual(model.phase, .recovering)
            XCTAssertEqual(model.report?.reconnectAttempts, 1)
            let retry = try XCTUnwrap(clock.jobs.last)
            old(stream)
            await flushUpdates()
            XCTAssertNil(model.patternSnapshot)
            if scenario == "stop" || scenario == "timeout" || scenario == "systemStop" {
                if scenario == "stop" { model.stop() }
                if scenario == "timeout" { clock.fire(20) }
                if scenario == "systemStop" { model.displayEnded(frames) }
                retry.action()
                XCTAssertTrue(joining.associationCallbacks.isEmpty)
                XCTAssertEqual(callbacks.count, 1)
                XCTAssertEqual(model.phase, scenario == "timeout" ? .failed : .stopped)
            } else {
                clock.fire(1)
                guard !joining.associationCallbacks.isEmpty else { return XCTFail("Missing SSID recheck") }
                if scenario == "wrongSSID" {
                    joining.associated("ANOTHER-AP")
                    XCTAssertEqual(checking.starts.count, 1)
                    XCTAssertEqual(model.issue, .differentNetwork)
                } else {
                    joining.associated()
                    guard checking.starts.count == 2 else { return XCTFail("Missing fresh discovery") }
                    checking.discoveries[1]()
                    let other = NWEndpoint.service(name: "Other", type: "_EasyConn._tcp.", domain: "local.", interface: nil)
                    checking.completions[1](.service(scenario == "changed" ? other : testService))
                    joining.associated()
                    if scenario == "changed" {
                        XCTAssertEqual(callbacks.count, 1)
                        XCTAssertEqual(model.issue, .dashboardChanged)
                    } else {
                        XCTAssertEqual(callbacks.count, 2)
                        let fresh = try XCTUnwrap(callbacks.last)
                        let watchdog = try XCTUnwrap(clock.jobs.last(where: { $0.seconds == 20 }))
                        var queued = stream
                        queued.frames = 1
                        queued.sentFrames = 0
                        queued.sentVideoBytes = 0
                        fresh(queued)
                        await flushUpdates()
                        XCTAssertFalse(watchdog.cancelled)
                        XCTAssertEqual(model.report?.reconnects, 0)
                        XCTAssertEqual(model.report?.encodedFrames, 13)
                        XCTAssertEqual(model.report?.sentFrames, 11)
                        var written = queued
                        written.sentFrames = 1
                        written.sentVideoBytes = 100
                        fresh(written)
                        await flushUpdates()
                        XCTAssertTrue(watchdog.cancelled)
                        XCTAssertEqual(model.report?.reconnects, 1)
                        XCTAssertEqual(model.report?.sentFrames, 12)
                        XCTAssertEqual(model.report?.sentVideoBytes, 1200)
                        watchdog.action() // A timeout already dispatched must be harmless.
                        XCTAssertTrue(model.busy)
                        XCTAssertTrue(frames.active)
                        XCTAssertNil(model.issue)
                        now += 1
                        fresh(stream)
                        await flushUpdates()
                        XCTAssertEqual(model.report?.reconnects, 1)
                        XCTAssertEqual(model.report?.sentFrames, 22)
                        XCTAssertEqual(model.report?.sentVideoBytes, 2200)
                        var terminal = stream
                        terminal.phase = .completed
                        fresh(scenario == "lostAgain" ? lost : terminal)
                        await flushUpdates()
                        XCTAssertEqual(model.phase, scenario == "lostAgain" ? .failed : .completed)
                        XCTAssertEqual(model.report?.reconnectAttempts, 1)
                        XCTAssertEqual(model.report?.encodedFrames, 24)
                    }
                }
            }
            XCTAssertFalse(frames.active)
            XCTAssertFalse(model.busy)
            XCTAssertEqual(ends, 1)
            XCTAssertTrue(joining.applyCalls.isEmpty)
        }
    }

    @MainActor private func flushUpdates() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }
}

@available(macOS 14, *)
extension WiFiConnectionTests {
    @MainActor func testBikePairingChecksExactSSIDBeforeAndAfterDiscovery() {
        let joining = FakeJoining(), checking = FakeEndpoint()
        let pairing = BikePairing(joining: joining, checking: checking)
        pairing.importPairing(syntheticQR)
        var handoffs: [NWEndpoint] = []
        pairing.verify { handoffs.append($0) }
        joining.associated("SYNTHETIC-AP")
        XCTAssertEqual(checking.starts.count, 1)
        checking.completions[0](.service(testService))
        joining.associated("synthetic-ap")
        XCTAssertTrue(handoffs.isEmpty)
        XCTAssertFalse(pairing.busy)
        XCTAssertEqual(pairing.status, "Wi-Fi changed or could not be verified.")

        pairing.verify { handoffs.append($0) }
        joining.associated("SYNTHETIC-AP")
        checking.completions[1](.service(testService))
        joining.associated("SYNTHETIC-AP")
        XCTAssertEqual(handoffs, [testService])
        XCTAssertEqual(pairing.status, "Dashboard verified.")
    }

    @MainActor func testBikePairingRejectsStaleCallbacksAfterStopOrRescan() {
        for rescan in [false, true] {
            let joining = FakeJoining(), checking = FakeEndpoint()
            let pairing = BikePairing(joining: joining, checking: checking)
            pairing.importPairing(syntheticQR)
            var handoffs = 0
            pairing.verify { _ in handoffs += 1 }
            joining.associated()
            let discovery = checking.completions[0]
            discovery(.service(testService))
            let finalCheck = joining.associationCallbacks.removeFirst()
            if rescan {
                pairing.stop()
                pairing.importPairing(syntheticQR)
            } else {
                pairing.stop()
            }
            pairing.verify { _ in handoffs += 1 }
            discovery(.service(testService))
            finalCheck("SYNTHETIC-AP")
            XCTAssertEqual(handoffs, 0)
            XCTAssertTrue(pairing.busy)
            XCTAssertEqual(joining.associationCallbacks.count, 1)
            pairing.stop()
            joining.associated()
            XCTAssertFalse(pairing.busy)
        }
    }

    @MainActor func testBikePairingRejectsAmbiguousServicesAndWrongRecoverySSID() {
        let joining = FakeJoining(), checking = FakeEndpoint()
        let pairing = BikePairing(joining: joining, checking: checking)
        pairing.importPairing(syntheticQR)
        var handoffs = 0
        pairing.verify { _ in handoffs += 1 }
        joining.associated()
        checking.completions[0](.multipleServices)
        XCTAssertEqual(pairing.status, "Multiple dashboards found.")
        XCTAssertFalse(pairing.busy)
        pairing.verify(recovering: true) { _ in handoffs += 1 }
        joining.associated("OTHER-SYNTHETIC-AP")
        XCTAssertEqual(pairing.status, "Current Wi-Fi does not match pairing.")
        XCTAssertEqual(checking.starts.count, 1)
        XCTAssertEqual(handoffs, 0)
        XCTAssertFalse(pairing.busy)
    }

    @MainActor func testBikePairingWaitsForAssociationAndHandsOffOnce() async throws {
        let joining = FakeJoining(), checking = FakeEndpoint()
        let pairing = BikePairing(joining: joining, checking: checking)
        pairing.importPairing(syntheticQR)
        var handoffs: [NWEndpoint] = []
        pairing.verify { handoffs.append($0) }
        joining.associated(nil)
        XCTAssertTrue(checking.starts.isEmpty)
        XCTAssertTrue(pairing.busy)
        // The association poll uses a one-second delay.
        for _ in 0..<50 where joining.associationCallbacks.isEmpty {
            try await Task.sleep(for: .milliseconds(100))
        }
        let association = try XCTUnwrap(joining.associationCallbacks.first)
        joining.associationCallbacks.removeFirst()
        association("SYNTHETIC-AP")
        let discovery = try XCTUnwrap(checking.completions.first)
        discovery(.service(testService))
        let finalCheck = try XCTUnwrap(joining.associationCallbacks.first)
        joining.associationCallbacks.removeFirst()
        finalCheck("SYNTHETIC-AP")
        finalCheck("SYNTHETIC-AP")
        discovery(.service(testService))
        XCTAssertEqual(handoffs, [testService])
        XCTAssertFalse(pairing.busy)
    }
}

@available(macOS 14, *)
extension WiFiConnectionTests {
    @MainActor func testModeHandoffSharesOnlyValidatedPairing() {
        let h = Harness()
        let bike = BikePairing(joining: h.joining, checking: h.endpoint)
        bike.useSharedPairing(h.model)
        XCTAssertTrue(bike.paired)
        XCTAssertTrue(h.joining.applyCalls.isEmpty)
        XCTAssertTrue(h.joining.associationCallbacks.isEmpty)
        XCTAssertTrue(h.endpoint.starts.isEmpty)
        XCTAssertFalse(h.model.mirrorTest)
        bike.importPairing("invalid")
        XCTAssertFalse(bike.paired)
        XCTAssertFalse(h.model.hasPairing)
        bike.importPairing(syntheticQR)
        XCTAssertTrue(h.model.hasPairing)
        XCTAssertEqual(h.model.pairedSSID, "SYNTHETIC-AP")
        XCTAssertTrue(h.joining.applyCalls.isEmpty)
        XCTAssertTrue(h.endpoint.starts.isEmpty)
        h.model.clearPairing()
        let next = BikePairing(joining: h.joining, checking: h.endpoint)
        next.useSharedPairing(h.model)
        XCTAssertFalse(next.paired)
    }

    @MainActor func testModeHandoffRespectsJoinAndOwnedNetwork() {
        let h = Harness()
        let bike = BikePairing(joining: h.joining, checking: h.endpoint)
        h.model.endpointInput = ""
        h.joiningStarted()
        bike.useSharedPairing(h.model)
        XCTAssertFalse(bike.paired)
        h.joining.applied()
        if !h.joining.associationCallbacks.isEmpty { h.joining.associated() }
        XCTAssertFalse(h.model.busy)
        XCTAssertTrue(h.model.ownsConfiguration)
        bike.useSharedPairing(h.model)
        XCTAssertTrue(bike.paired)
        XCTAssertFalse(bike.canScan)
        bike.importPairing("invalid")
        XCTAssertTrue(h.model.hasPairing)
        XCTAssertTrue(bike.paired)
        XCTAssertEqual(h.joining.applyCalls.count, 1)
        XCTAssertTrue(h.endpoint.starts.isEmpty)
    }
}

@available(macOS 14, *)
extension WiFiConnectionTests {
    @MainActor func testNavigationJoinTracksConfigurationAndNeverUsesMirrorEndpoint() {
        let h = Harness()
        let bike = BikePairing(joining: h.joining, checking: h.endpoint)
        bike.useSharedPairing(h.model)
        bike.connect()
        h.joining.configured()
        h.joining.applied()
        h.joining.associated()
        XCTAssertEqual(h.model.phase, .associated)
        XCTAssertFalse(bike.busy)
        XCTAssertTrue(bike.status.hasPrefix("Joined"))
        XCTAssertTrue(h.endpoint.starts.isEmpty)
        XCTAssertTrue(h.model.canForget)
        XCTAssertFalse(bike.canScan)
        h.model.forgetConfiguration()
        h.joining.configured()
        h.joining.configured()
        XCTAssertTrue(bike.canScan)
        XCTAssertEqual(h.joining.removals, ["SYNTHETIC-AP"])
    }

    @MainActor func testNavigationStopWaitsForSystemJoinBeforeModeExit() {
        let h = Harness()
        let bike = BikePairing(joining: h.joining, checking: h.endpoint)
        bike.useSharedPairing(h.model)
        bike.connect()
        h.joining.configured()
        bike.stop()
        XCTAssertTrue(bike.busy)
        XCTAssertTrue(h.model.busy)
        h.joining.applied()
        XCTAssertFalse(bike.busy)
        XCTAssertFalse(h.model.busy)
        XCTAssertTrue(h.model.canForget)
        XCTAssertTrue(h.joining.associationCallbacks.isEmpty)
        XCTAssertTrue(h.endpoint.starts.isEmpty)
    }
}
