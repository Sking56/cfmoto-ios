#if os(macOS)
import Foundation
import CoreFoundation
import CoreMedia
import Network
import CapturedVideo
import OpenCFMotoVideo
import OpenCFMotoCore
@testable import EasyConnectTransport
@testable import WiFiConnection
import XCTest
import Darwin

private struct FixtureError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

private func require(_ condition: Bool, _ message: String) throws {
    if !condition { throw FixtureError(message) }
}

// Inspect the actual export independently of the report's encoder. Keep failures free of values.
private func verifyExport(_ json: String?, scenario: String, frames: Int, attempts: Int, elapsed: TimeInterval) throws {
    guard let json, let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else {
        throw FixtureError("Missing or invalid report export")
    }
    let counters: Set<String> = ["capturedFrames", "replacedFrames", "encodedFrames", "sentFrames", "sentVideoBytes",
        "mediaStarts", "encoderResets", "queueDepth", "peakQueueDepth", "reconnectAttempts", "reconnects"]
    let rates: Set<String> = ["durationSeconds", "captureFPS", "encodedFPS", "videoKbps"]
    let timings: Set<String> = ["wakeMS", "firstFrameMS", "consentToDisplayMS", "consentToTransportMS", "consentToVideoWriteMS"]
    let labels: Set<String> = ["state", "thermal", "peakThermal"]
    let required = counters.union(rates).union(labels).union(["schemaVersion"])
    let allowed = required.union(timings).union(["lastInterruption", "reason", "failureStage"])
    try require(required.isSubset(of: Set(object.keys)) && Set(object.keys).isSubset(of: allowed), "Unexpected report keys")
    func number(_ key: String) -> Double? {
        guard let value = object[key] as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
              value.doubleValue.isFinite else { return nil }
        return value.doubleValue
    }
    for key in counters.union(["schemaVersion"]) {
        guard let value = number(key) else { throw FixtureError("Invalid report counter type") }
        try require(value >= 0 && value.rounded() == value, "Invalid report counter")
    }
    for key in rates {
        try require((number(key) ?? -1) >= 0, "Invalid report rate")
    }
    for key in timings where object[key] != nil {
        guard let value = number(key) else { throw FixtureError("Invalid report timing type") }
        // These are elapsed milliseconds. An absolute uptime timestamp is never appropriate.
        try require(value >= 0 && value <= (elapsed + 2) * 1000 && value.rounded() == value, "Invalid report timing")
    }
    try require((number("durationSeconds") ?? .infinity) <= 120, "Invalid report duration")
    try require(number("schemaVersion") == 1 && number("sentFrames") == Double(frames) &&
                number("reconnectAttempts") == Double(attempts) &&
                number("reconnects") == Double(["resume", "stall", "twice"].contains(scenario) ? 1 : 0), "Incorrect report counters")
    if frames > 0 { try require((number("sentVideoBytes") ?? 0) > 0, "Missing report video bytes") }
    let stopped = ["resume", "stall", "stop"].contains(scenario)
    try require(object["state"] as? String == (stopped ? "Stopped" : "Failed"), "Incorrect report state")
    let reason = object["reason"] as? String
    if object["reason"] != nil { try require(reason != nil, "Invalid report reason type") }
    if scenario == "timeout" {
        try require(reason == WiFiProbeIssue.recoveryTimeout.rawValue, "Incorrect report reason")
    } else if stopped {
        try require(reason == nil || reason == "stopped", "Incorrect report reason")
    } else {
        try require(reason == "connectionLost", "Incorrect report reason")
    }
    let thermal = ["Unknown", "Nominal", "Fair", "Serious", "Critical"]
    for key in ["thermal", "peakThermal"] {
        try require(thermal.contains(object[key] as? String ?? ""), "Invalid thermal label")
    }
    if let value = object["lastInterruption"] {
        try require(value as? String == "connectionLost", "Invalid interruption label")
    }
    if let value = object["failureStage"] {
        try require(["Idle", "Listening", "Connecting", "Negotiating", "Streaming", "Stopping"].contains(value as? String ?? ""), "Invalid failure stage")
    }
    for secret in ["SYNTHETIC-AP", "fixture-only-0001", "pairing.example.invalid", "127.0.0.1", "localhost",
                   "http://", "https://", "_EasyConn", "pxc", "h264", "sps", "pps", "idr", "uptime"] {
        try require(json.range(of: secret, options: .caseInsensitive) == nil, "Sensitive report content")
    }
}

// Buffers are created once and remain read-only after publication.
private final class FixtureFrames: @unchecked Sendable {
    private let buffers: [CVPixelBuffer]
    init() throws {
        let source = try SyntheticFrameSource(width: 800, height: 400)
        buffers = try (0..<8).map { try source.frame(sequence: UInt64($0)) }
    }
    func offer(_ index: Int, attempt: Int, to display: DashboardFrames) {
        guard buffers.indices.contains(index) else { return }
        display.offer(buffers[index], time: CMTime(value: Int64(attempt * 100 + index), timescale: 30),
                      layout: CaptureImageLayout(orientation: 1))
    }
}

private final class TerminalSnapshots: @unchecked Sendable {
    private let lock = NSLock()
    private var snapshots: [Int: EasyConnectTestSnapshot] = [:]

    func record(_ snapshot: EasyConnectTestSnapshot, attempt: Int) {
        guard !snapshot.active else { return }
        lock.lock(); defer { lock.unlock() }
        if snapshots[attempt] == nil { snapshots[attempt] = snapshot }
    }

    func terminal(attempt: Int) -> EasyConnectTestSnapshot? {
        lock.lock(); defer { lock.unlock() }
        return snapshots[attempt]
    }
}

@MainActor
private final class AssociatedWiFi: WiFiJoining {
    var available: Bool { true }
    var checks = 0
    var mutations = 0
    func configuredSSIDs(_ completion: @escaping @MainActor ([String]) -> Void) { completion([]) }
    func apply(_ plan: WiFiJoinPlan, completion: @escaping @MainActor (WiFiJoinOutcome) -> Void) {
        mutations += 1
        completion(.failed)
    }
    func currentSSID(_ completion: @escaping @MainActor (String?) -> Void) {
        checks += 1
        completion("SYNTHETIC-AP")
    }
    func removeConfiguration(ssid: String) { mutations += 1 }
}

@MainActor
private final class DiscoveredDashboard: WiFiEndpointChecking {
    let service = NWEndpoint.service(name: "Fixture", type: "_EasyConn._tcp.", domain: "local.", interface: nil)
    var discoveries = 0
    func start(_ target: WiFiCheckTarget, found: @escaping @MainActor () -> Void,
               completion: @escaping @MainActor (WiFiEndpointOutcome) -> Void) {
        guard case .dashboard = target else { completion(.failed); return }
        discoveries += 1
        found()
        completion(.service(service))
    }
    func cancel() {}
}

// Nonblocking stdout keeps both startup and shutdown bounded. Stderr goes to XCTest's stderr.
@MainActor
private final class RecoveryChild {
    let process = Process()
    private let output = Pipe()
    private var pending = Data()
    private(set) var lines: [Data] = []
    private(set) var eof = false

    init(python: String, root: URL, scenario: String) throws {
        try require(python.hasPrefix("/"), "RECOVERY_PYTHON must be absolute")
        process.executableURL = URL(fileURLWithPath: python)
        process.currentDirectoryURL = root
        // Prefer the inspector built alongside this test bundle, whether
        // SwiftPM used its default scratch path or the recovery tool's path.
        let sibling = Bundle(for: RecoveryLoopbackTests.self).bundleURL
            .deletingLastPathComponent().appendingPathComponent("VideoInspector")
        let inspector = FileManager.default.isExecutableFile(atPath: sibling.path)
            ? sibling : root.appendingPathComponent("build/SwiftPM/debug/VideoInspector")
        process.arguments = [
            root.appendingPathComponent("Tools/verify_recovery.py").path,
            "--scenario", scenario, "--inspector",
            inspector.path
        ]
        process.standardOutput = output
        process.standardError = FileHandle.standardError
        let fd = output.fileHandleForReading.fileDescriptor
        let flags = fcntl(fd, F_GETFL)
        try require(flags >= 0 && fcntl(fd, F_SETFL, flags | O_NONBLOCK) >= 0, "Cannot configure stdout")
        try process.run()
        output.fileHandleForWriting.closeFile()
    }

    func poll() throws {
        guard !eof else { return }
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = Darwin.read(output.fileHandleForReading.fileDescriptor, &buffer, buffer.count)
            if count == 0 { eof = true; break }
            if count < 0 {
                if errno == EAGAIN || errno == EWOULDBLOCK { break }
                if errno == EINTR { continue }
                throw FixtureError("Cannot read child stdout")
            }
            pending.append(contentsOf: buffer.prefix(count))
            try require(pending.count <= 65536, "Excess child output")
            while let newline = pending.firstIndex(of: 10) {
                lines.append(Data(pending[..<newline]))
                pending.removeSubrange(...newline)
                try require(lines.count <= 2, "Unexpected extra child output")
            }
        }
    }

    func cleanup() {
        if process.isRunning {
            process.terminate()
            for _ in 0..<50 where process.isRunning { usleep(10_000) }
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        output.fileHandleForReading.closeFile()
    }
}

@MainActor
final class RecoveryLoopbackTests: XCTestCase {
    func testResume() async throws { try await verify("resume") }
    func testTwice() async throws { try await verify("twice") }
    func testDisabled() async throws { try await verify("disabled") }
    func testStop() async throws { try await verify("stop") }
    func testEarly() async throws { try await verify("early") }
    func testStall() async throws { try await verify("stall") }
    func testRecoveryWindowExpires() async throws { try await verify("timeout") }

    private func verify(_ scenario: String) async throws {
        let verificationStarted = ProcessInfo.processInfo.systemUptime
        guard let python = ProcessInfo.processInfo.environment["RECOVERY_PYTHON"], !python.isEmpty else {
            throw XCTSkip("Set RECOVERY_PYTHON to run the recovery loopback fixture")
        }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let child = try RecoveryChild(python: python, root: root, scenario: scenario)
        defer { child.cleanup() }
        let listeningLimit = ProcessInfo.processInfo.systemUptime + 10
        while child.lines.isEmpty && child.process.isRunning && ProcessInfo.processInfo.systemUptime < listeningLimit {
            try child.poll()
            if child.lines.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        }
        try child.poll()
        guard let line = child.lines.first,
              let event = try JSONSerialization.jsonObject(with: line) as? [String: Any],
              event["event"] as? String == "listening",
              let ports = event["ports"] as? [UInt16], ports.count == 4,
              ports.allSatisfy({ $0 > 0 }), Set(ports).count == 4 else {
            throw FixtureError("Missing or invalid listening event within 10 seconds")
        }

        let fixture = try EasyConnectTestConfiguration(host: "127.0.0.1", ports: ports,
                                                        scope: .loopback, profile: .dashboard)
        let joining = AssociatedWiFi(), discovery = DiscoveredDashboard()
        let frames = try FixtureFrames()
        let terminals = TerminalSnapshots()
        var configurations: [EasyConnectTestConfiguration] = []
        var adapterError: Error?
        let model = WiFiConnectionModel(joining: joining, checking: discovery, startPattern: { source, update in
            do {
                let config = try EasyConnectTestConfiguration(loopback: fixture, preserving: source)
                let attempt = configurations.count
                configurations.append(config)
                if let display = config.display { frames.offer(0, attempt: attempt, to: display) }
                let display = config.display
                let session = EasyConnectTestSession(configuration: config, updated: { snapshot in
                    terminals.record(snapshot, attempt: attempt)
                    if snapshot.phase == .streaming, (1...7).contains(snapshot.frames), let display {
                        frames.offer(snapshot.frames, attempt: attempt, to: display)
                    }
                    update(snapshot)
                })
                session.start()
                return { session.stop() }
            } catch {
                adapterError = error
                var failed = EasyConnectTestSnapshot()
                failed.phase = .failed
                failed.failure = .invalidConfiguration
                update(failed)
                return {}
            }
        })
        model.importPairing("https://pairing.example.invalid/?ssid=SYNTHETIC-AP&pwd=fixture-only-0001&auth=wpa2-psk&action=9")
        // Exercise the default manual session for resume and timed bounds for other cases.
        if scenario != "resume" { model.selectMirrorDuration(.one) }
        model.setAutoRecover(scenario != "disabled")
        var ends = 0
        guard let display = model.requestMirror(endSharing: { ends += 1 }) else {
            throw FixtureError("Could not request mirror")
        }
        defer { if model.busy { model.stop() } }
        frames.offer(0, attempt: -1, to: display)
        model.displaySelected()
        model.displayReady(display)
        var deadline: DispatchTime?
        var stopped = false
        var sawRecovery = false
        var recoveryStarted: TimeInterval?
        let limit = ProcessInfo.processInfo.systemUptime + 50
        while model.busy && ProcessInfo.processInfo.systemUptime < limit {
            try child.poll()
            try require(child.process.isRunning, "Child exited while model was busy")
            if let error = adapterError { throw error }
            if model.phase == .recovering {
                sawRecovery = true
                recoveryStarted = recoveryStarted ?? ProcessInfo.processInfo.systemUptime
                try require(display.active && ends == 0, "Capture released during recovery")
                if scenario == "resume" {
                    try require(configurations.first?.continuity != nil && configurations.first?.continuity?.deadline == nil,
                                "Manual session acquired a deadline")
                } else {
                    guard let original = configurations.first?.continuity?.deadline else {
                        throw FixtureError("Missing original deadline")
                    }
                    deadline = deadline ?? original
                }
                if scenario == "stop" && !stopped { stopped = true; model.stop() }
            }
            if configurations.count == 2 {
                let timingOut = scenario == "timeout" && model.issue == .recoveryTimeout
                try require(display.active || stopped || timingOut, "Capture released before retry completed")
                try require(configurations[0].continuity === configurations[1].continuity, "Continuity changed")
                if let deadline {
                    try require(configurations[1].continuity?.deadline == deadline, "Deadline changed")
                }
                if scenario == "resume" || scenario == "stall",
                   let written = model.patternSnapshot?.firstVideoWriteUptime,
                   ProcessInfo.processInfo.systemUptime >= written + 1, !stopped {
                    stopped = true
                    model.stop()
                }
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        try require(!model.busy, "Model timed out")
        let disconnects = scenario == "twice" ? 2 : 1
        for attempt in 0..<disconnects {
            guard let terminal = terminals.terminal(attempt: attempt) else {
                throw FixtureError("Missing terminal snapshot for attempt \(attempt)")
            }
            try require(terminal.phase == .failed && terminal.failure == .connectionLost,
                        "Unexpected disconnect failure on attempt \(attempt)")
            if scenario == "stall" {
                try require(terminal.detail == "No video requests for 10 seconds", "Missing video watchdog failure")
            } else {
                try require(!(terminal.detail ?? "").contains("No video requests"), "Unexpected video watchdog failure")
            }
        }
        let retry = ["resume", "stall", "twice", "timeout"].contains(scenario)
        let expectedRecovery = retry || scenario == "stop"
        try require(sawRecovery == expectedRecovery, "Unexpected recovery transition")
        try require(configurations.count == (retry ? 2 : 1), "Unexpected transport attempts")
        try require(discovery.discoveries == configurations.count, "Missing fresh discovery")
        try require(joining.checks == configurations.count * 2 && joining.mutations == 0, "Unexpected Wi-Fi activity")
        try require(model.report?.reconnectAttempts == (expectedRecovery ? 1 : 0), "Unexpected retry count")
        try require(model.report?.reconnects == (retry && scenario != "timeout" ? 1 : 0),
                    "Unexpected resumed count")
        let expectedPhase: WiFiProbePhase = ["resume", "stall", "stop"].contains(scenario) ? .stopped : .failed
        try require(model.phase == expectedPhase, "Unexpected terminal phase: \(model.phase)")
        try require(!display.active && ends == 1 && !model.canStop, "Incomplete cleanup")
        if scenario == "timeout" {
            guard let recoveryStarted else { throw FixtureError("Missing recovery start") }
            let elapsed = ProcessInfo.processInfo.systemUptime - recoveryStarted
            try require(model.issue == .recoveryTimeout && (19...25).contains(elapsed),
                        "Unexpected recovery timeout or duration: \(elapsed)")
        }
        let expectedFrames = scenario == "early" ? 0 : (retry && scenario != "timeout" ? 16 : 8)
        try require((model.report?.sentFrames ?? 0) == expectedFrames, "Unexpected video write count")
        try verifyExport(model.report?.json, scenario: scenario, frames: expectedFrames,
                         attempts: expectedRecovery ? 1 : 0,
                         elapsed: ProcessInfo.processInfo.systemUptime - verificationStarted)
        let exitLimit = ProcessInfo.processInfo.systemUptime + 10
        while child.process.isRunning && ProcessInfo.processInfo.systemUptime < exitLimit {
            try child.poll()
            try await Task.sleep(for: .milliseconds(20))
        }
        try require(!child.process.isRunning && child.process.terminationStatus == 0, "Child did not pass")
        try child.poll()
        guard child.lines.count == 2,
              let result = try JSONSerialization.jsonObject(with: child.lines[1]) as? [String: Any],
              result["result"] as? String == "PASS",
              result["attempts"] as? Int == (retry ? 2 : 1),
              let decoded = result["decoded_frames"] as? Int,
              decoded == expectedFrames else {
            throw FixtureError("Invalid child verification result")
        }
        print("PASS: recovery loopback scenario=\(scenario)")
    }
}
#endif
