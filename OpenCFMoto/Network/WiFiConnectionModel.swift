import Combine
import Network
import Foundation
#if canImport(OpenCFMotoCore)
import OpenCFMotoCore
import EasyConnectTransport
import CapturedVideo
#endif

enum WiFiJoinOutcome: Sendable { case applied, alreadyAssociated, denied, invalidConfiguration, notForeground, unauthorized, pending, failed }
enum WiFiEndpointOutcome: Sendable { case service(NWEndpoint), reachable, localNetworkDenied, unexpectedPath, failed, multipleServices, browseFailed }
enum WiFiCheckTarget: Sendable { case manual(WiFiProbeEndpoint), easyConnect, dashboard }

@MainActor
protocol WiFiJoining: AnyObject {
    var available: Bool { get }
    func configuredSSIDs(_ completion: @escaping @MainActor ([String]) -> Void)
    func apply(_ plan: WiFiJoinPlan, completion: @escaping @MainActor (WiFiJoinOutcome) -> Void)
    func currentSSID(_ completion: @escaping @MainActor (String?) -> Void)
    func removeConfiguration(ssid: String)
}

@MainActor
protocol WiFiEndpointChecking: AnyObject {
    func start(_ target: WiFiCheckTarget, found: @escaping @MainActor () -> Void,
               completion: @escaping @MainActor (WiFiEndpointOutcome) -> Void)
    func cancel()
}

enum WiFiProbePhase: String {
    case idle = "Idle", preparing = "Preparing", joining = "Joining"
    case awaitingSystem = "Waiting for system join result"
    case association = "Checking Wi-Fi", endpoint = "Checking endpoint"
    case selectingDisplay = "Waiting for display sharing", mirroring = "Mirroring"
    case settling = "Waiting for Wi-Fi after joining"
    case recovering = "Reconnecting to dashboard"
    case pattern = "Dashboard test", completed = "Test finished", stopping = "Stopping"
    case browsing = "Finding dashboard"
    case confirming = "Confirming Wi-Fi", associated = "Wi-Fi verified"
    case reachable = "Endpoint check passed", stopped = "Stopped", failed = "Failed"
    case removing = "Removing app configuration", removed = "App configuration removed"
}

enum WiFiProbeIssue: String, CaseIterable {
    case recoveryTimeout = "Reconnect window ended. Start sharing again."
    case dashboardChanged = "Dashboard changed. Check MotoPlay before sharing again."
    case unresolved = "Invalid EasyConnect service"
    case discoveryTimeout = "No EasyConnect service found"
    case browseFailed = "EasyConnect discovery failed"
    case multipleServices = "Multiple EasyConnect services found"
    case invalidPairing = "Invalid pairing configuration"
    case missingMode = "Pairing network mode is missing"
    case unsupportedMode = "Pairing network mode is not supported"
    case missingAuthentication = "Pairing authentication is missing"
    case unsupportedAuthentication = "Pairing authentication is not supported"
    case invalidPassphrase = "Invalid WPA personal passphrase"
    case invalidEndpoint = "Enter a private IPv4 endpoint"
    case unavailable = "Wi-Fi joining unavailable on this device"
    case notForeground = "Return to OpenCFMoto before joining"
    case denied = "Wi-Fi join declined"
    case unauthorized = "Wi-Fi capability is not authorized by signing"
    case joinPending = "System join is still pending; retry is unavailable"
    case systemPending = "Another system join request is pending"
    case joinFailed = "Wi-Fi configuration failed"
    case configurationTimeout = "App configuration query timed out"
    case associationUnavailable = "Current Wi-Fi could not be verified"
    case differentNetwork = "Current Wi-Fi does not match pairing"
    case localNetworkDenied = "Local Network access denied; check Settings"
    case unexpectedPath = "Endpoint did not use Wi-Fi"
    case endpointFailed = "Endpoint connection failed"
    case endpointTimeout = "Endpoint connection timed out"
    case removalPending = "Configuration removal is not confirmed; check Settings"
}

// Export only explicit counters and app-defined states. Never serialize the network
// configuration, transport snapshot, system errors, screen metadata or peer.
struct MirrorReport {
    var durationSeconds = 0.0
    var captureFPS = 0.0
    var encodedFPS = 0.0
    var videoKbps = 0.0
    var capturedFrames = 0
    var replacedFrames = 0
    var encodedFrames = 0
    var sentFrames = 0
    var sentVideoBytes = 0
    var mediaStarts = 0
    var encoderResets = 0
    var queueDepth = 0
    var peakQueueDepth = 0
    var reconnectAttempts = 0
    var reconnects = 0
    var wakeMS: Int?
    var firstFrameMS: Int?
    var consentToDisplayMS: Int?
    var consentToTransportMS: Int?
    var consentToVideoWriteMS: Int?
    var lastInterruption: String?
    var state = "Starting"
    var reason: String?
    var failureStage: String?
    var thermal = "Unknown"
    var peakThermal = "Unknown"

    mutating func sample(_ snapshot: EasyConnectTestSnapshot, previous: MirrorReport,
                         frames: DashboardFrames?, thermalState: ProcessInfo.ThermalState) {
        encodedFrames = SessionCount.adding(previous.encodedFrames, snapshot.frames)
        sentFrames = SessionCount.adding(previous.sentFrames, snapshot.sentFrames)
        sentVideoBytes = SessionCount.adding(previous.sentVideoBytes, snapshot.sentVideoBytes)
        mediaStarts = SessionCount.adding(previous.mediaStarts, snapshot.mediaStarts)
        encoderResets = SessionCount.adding(previous.encoderResets, snapshot.encoderResets)
        queueDepth = snapshot.active ? snapshot.queueDepth : 0
        peakQueueDepth = max(previous.peakQueueDepth, snapshot.peakQueueDepth)
        wakeMS = previous.wakeMS ?? snapshot.wakeAcceptedMS
        firstFrameMS = previous.firstFrameMS ?? snapshot.firstFrameMS
        state = snapshot.phase.rawValue
        reason = snapshot.failure?.rawValue
        failureStage = snapshot.failedDuring?.rawValue
        updateCapture(frames)
        let levels = ["Nominal", "Fair", "Serious", "Critical"]
        let index = thermalState.rawValue
        if levels.indices.contains(index) {
            thermal = levels[index]
            if index > (levels.firstIndex(of: peakThermal) ?? -1) { peakThermal = thermal }
        }
    }

    mutating func updateCapture(_ frames: DashboardFrames?) {
        if let stats = frames?.statistics {
            durationSeconds = stats.seconds
            capturedFrames = stats.captured
            replacedFrames = stats.replaced
        }
        if durationSeconds >= 1 {
            captureFPS = Double(capturedFrames) / durationSeconds
            encodedFPS = Double(encodedFrames) / durationSeconds
            videoKbps = Double(sentVideoBytes) * 0.008 / durationSeconds
        }
    }

    var json: String? {
        let phases: [EasyConnectTestPhase] = [.idle, .listening, .connecting, .negotiating, .streaming,
                                               .completed, .stopped, .failed, .stopping]
        let errors: [EasyConnectTestError] = [.invalidConfiguration, .listenerFailed, .connectionLost,
            .unexpectedPath, .localNetworkDenied, .wakeRejected, .protocolViolation, .unsupportedCapture,
            .writeQueueFull, .sendFailed, .identityFailed, .encoderFailed, .deadline, .stopped]
        let states = Set(phases.map(\.rawValue) + ["Starting", "Reconnecting"])
        let reasons = Set(errors.map(\.rawValue) + WiFiProbeIssue.allCases.map(\.rawValue))
        let stages = Set(phases.map(\.rawValue))
        let interruptions = Set([EasyConnectTestError.connectionLost, .sendFailed].map(\.rawValue))
        let thermals: Set<String> = ["Unknown", "Nominal", "Fair", "Serious", "Critical"]
        guard states.contains(state), reason.map(reasons.contains) ?? true,
              failureStage.map(stages.contains) ?? true, lastInterruption.map(interruptions.contains) ?? true,
              thermals.contains(thermal), thermals.contains(peakThermal),
              [durationSeconds, captureFPS, encodedFPS, videoKbps].allSatisfy({ $0.isFinite && $0 >= 0 }),
              [capturedFrames, replacedFrames, encodedFrames, sentFrames, sentVideoBytes, mediaStarts,
               encoderResets, queueDepth, peakQueueDepth, reconnectAttempts, reconnects].allSatisfy({ $0 >= 0 }),
              [wakeMS, firstFrameMS, consentToDisplayMS, consentToTransportMS, consentToVideoWriteMS]
                .allSatisfy({ ($0 ?? 0) >= 0 }) else { return nil }
        var fields: [String: Any] = [
            "schemaVersion": 1, "durationSeconds": durationSeconds, "captureFPS": captureFPS,
            "encodedFPS": encodedFPS, "videoKbps": videoKbps, "capturedFrames": capturedFrames,
            "replacedFrames": replacedFrames, "encodedFrames": encodedFrames, "sentFrames": sentFrames,
            "sentVideoBytes": sentVideoBytes, "mediaStarts": mediaStarts, "encoderResets": encoderResets,
            "queueDepth": queueDepth, "peakQueueDepth": peakQueueDepth, "reconnectAttempts": reconnectAttempts,
            "reconnects": reconnects, "state": state, "thermal": thermal, "peakThermal": peakThermal
        ]
        if let wakeMS { fields["wakeMS"] = wakeMS }
        if let firstFrameMS { fields["firstFrameMS"] = firstFrameMS }
        if let consentToDisplayMS { fields["consentToDisplayMS"] = consentToDisplayMS }
        if let consentToTransportMS { fields["consentToTransportMS"] = consentToTransportMS }
        if let consentToVideoWriteMS { fields["consentToVideoWriteMS"] = consentToVideoWriteMS }
        if let lastInterruption { fields["lastInterruption"] = lastInterruption }
        if let reason { fields["reason"] = reason }
        if let failureStage { fields["failureStage"] = failureStage }
        guard let data = try? JSONSerialization.data(withJSONObject: fields, options: [.prettyPrinted, .sortedKeys]) else {
            return nil
        }
        return String(decoding: data, as: UTF8.self)
    }
}

// Keep at most one queued update per mirror phase segment. The transport
// remains unthrottled and terminal events retain their ordering on the main queue.
final class MirrorSnapshotDelivery: @unchecked Sendable {
    private final class Slot: @unchecked Sendable {
        var snapshot: EasyConnectTestSnapshot
        init(_ snapshot: EasyConnectTestSnapshot) { self.snapshot = snapshot }
    }
    private let lock = NSLock()
    private let mirror: Bool
    private var pending: Slot?
    private var lastPhase: EasyConnectTestPhase?
    private var sawWrite = false

    init(mirror: Bool) { self.mirror = mirror }

    func submit(_ snapshot: EasyConnectTestSnapshot,
                deliver: @escaping @MainActor @Sendable (EasyConnectTestSnapshot) -> Void) {
        lock.lock(); defer { lock.unlock() }
        guard mirror else {
            DispatchQueue.main.async { deliver(snapshot) }
            return
        }
        let phaseChanged = lastPhase != snapshot.phase
        lastPhase = snapshot.phase
        let firstWrite = snapshot.phase == .streaming && snapshot.sentFrames > 0 && !sawWrite
        if firstWrite { sawWrite = true }
        if !snapshot.active || phaseChanged || firstWrite {
            // Seal the preceding slot before enqueuing a boundary. Later updates
            // cannot replace a pre-write snapshot with a post-write snapshot.
            pending = nil
            DispatchQueue.main.async { deliver(snapshot) }
        } else if let pending {
            pending.snapshot = snapshot
        } else {
            let slot = Slot(snapshot)
            pending = slot
            DispatchQueue.main.async {
                self.lock.lock()
                let latest = slot.snapshot
                if self.pending === slot { self.pending = nil }
                self.lock.unlock()
                deliver(latest)
            }
        }
    }
}

// Owns one foreground setup attempt. A system apply cannot be cancelled; its callback must settle
// before another apply is admitted. Stop suppresses all follow-on association/socket work.
@MainActor
final class WiFiConnectionModel: ObservableObject {
    typealias Scheduler = @MainActor (TimeInterval, @escaping @MainActor () -> Void) -> (() -> Void)
    @Published private(set) var phase: WiFiProbePhase = .idle
    @Published private(set) var issue: WiFiProbeIssue?
    @Published private(set) var pairedSSID: String?
    @Published private(set) var authenticationHint: String?
    @Published private(set) var hasPairing = false
    @Published private(set) var busy = false
    private func finishNavigationJoin() {
        let settled = navigationSettled
        navigationSettled = nil
        settled?()
    }
    private var navigationSettled: (@MainActor () -> Void)?
    private(set) var startedAt = Date()
    @Published private(set) var ownsConfiguration = false
    @Published var endpointInput = ""
    @Published private(set) var patternSnapshot: EasyConnectTestSnapshot?
    typealias StartPattern = (EasyConnectTestConfiguration, @escaping @Sendable (EasyConnectTestSnapshot) -> Void) -> () -> Void
    private let startPattern: StartPattern
    private var stopPattern: (() -> Void)?
    private var display: DashboardFrames?
    private var endSharing: (() -> Void)?
    @Published private(set) var mirrorTest = false
    @Published private(set) var report: MirrorReport?
    @Published private(set) var autoRecover = false
    private var continuity: MirrorContinuity?
    private var originalService: NWEndpoint?
    private var cancelRecovery: (() -> Void)?
    private var previous = MirrorReport()
    private var lastSample: TimeInterval = 0
    @Published private(set) var displayWasSelected = false
    private var consentUptime: TimeInterval?

    func setAutoRecover(_ enabled: Bool) {
        guard !busy else { return }
        autoRecover = enabled
    }
    @Published private(set) var mirrorDuration: MirrorDuration = .manual

    func selectMirrorDuration(_ duration: MirrorDuration) {
        guard !busy else { return }
        mirrorDuration = duration
    }
    // A validated in-memory plan can be reused across modes. Neither an
    // association result nor permission to transmit is part of this value.
    private(set) var plan: WiFiJoinPlan?
    private var ownedSSID: String?
    private var pendingApply = false
    private var stopRequested = false
    private var generation: UInt64 = 0
    @Published private var foreground = true
    private var cancelDeadline: (() -> Void)?
    private var cancelPoll: (() -> Void)?
    private let joining: any WiFiJoining
    private let checking: any WiFiEndpointChecking
    private let schedule: Scheduler
    private let uptime: () -> TimeInterval
    private var settleUntil: TimeInterval = 0

    func clearDiagnostics() {
        guard !busy else { return }
        previous = MirrorReport()
        report = nil
    }

    init(joining: any WiFiJoining, checking: any WiFiEndpointChecking,
         schedule: @escaping Scheduler = WiFiConnectionModel.liveSchedule,
         uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         startPattern: @escaping StartPattern = { configuration, update in
             let session = EasyConnectTestSession(configuration: configuration, updated: update)
             session.start()
             return { session.stop() }
         }) {
        self.uptime = uptime
        self.startPattern = startPattern
        self.joining = joining; self.checking = checking; self.schedule = schedule
    }

    var available: Bool { joining.available }
    var canImport: Bool { !busy && ownedSSID == nil }
    var joinOnly: Bool { endpointInput.isEmpty }
    var canVerify: Bool { !busy && hasPairing && available && foreground }
    var canConnect: Bool { !busy && hasPairing && available && foreground && (joinOnly || endpoint != nil) }
    var canStop: Bool { busy && !stopRequested && phase != .removing }
    var canForget: Bool { !busy && ownedSSID != nil }
    var endpoint: WiFiProbeEndpoint? { try? WiFiProbeEndpoint(host: endpointInput) }

    func importPairing(_ payload: String) {
        guard canImport else { return }
        patternSnapshot = nil
        authenticationHint = nil
        plan = nil; hasPairing = false; pairedSSID = nil; issue = nil; phase = .idle
        do {
            let candidate = try WiFiJoinPlan(payload: payload)
            plan = candidate; pairedSSID = candidate.ssid; hasPairing = true
        } catch let error as WiFiPlanError {
            if error == .unsupportedAuthentication,
               let value = try? PairingConfiguration.parse(payload).authentication {
                authenticationHint = Self.safeAuthenticationHint(value)
            }
            issue = switch error {
            case .invalidSSID: .invalidPairing
            case .missingMode: .missingMode
            case .unsupportedMode: .unsupportedMode
            case .missingAuthentication: .missingAuthentication
            case .unsupportedAuthentication: .unsupportedAuthentication
            case .invalidPassphrase: .invalidPassphrase
            case .invalidEndpoint: .invalidEndpoint
            }
        } catch { issue = .invalidPairing }
    }

    // The QR is untrusted. Never echo an arbitrary query value into diagnostics.
    private static func safeAuthenticationHint(_ value: String) -> String {
        let label = value.lowercased()
        let known = ["wpa2", "wpa3", "wpa/wpa2", "wpa2/wpa3", "wpa-psk/wpa2-psk",
                     "wpa2-psk/wpa3-sae", "wpa2-personal", "wpa-personal", "wpa2-eap",
                     "wpa-eap", "wpa3-sae", "sae", "psk", "wep", "open", "none", "nopass"]
        if let match = known.first(where: { $0 == label }) { return match.uppercased() }
        if let code = UInt8(label), String(code) == label { return "Code \(code)" }
        if label != label.trimmingCharacters(in: .whitespacesAndNewlines) {
            return "Extra whitespace"
        }
        return "Unknown format (\(value.utf8.count) bytes)"
    }

    func clearPairing() {
        guard canImport else { return }
        patternSnapshot = nil
        authenticationHint = nil
        plan = nil; pairedSSID = nil; hasPairing = false; issue = nil; phase = .idle
    }

    func reportInputIssue(_ issue: WiFiProbeIssue) {
        guard !busy else { return }; self.issue = issue
    }

    func verifyCurrentWiFi() {
        checkCurrentNetwork(target: nil)
    }

    func findDashboard() {
        checkCurrentNetwork(target: .easyConnect)
    }

    func requestMirror(endSharing: @escaping () -> Void) -> DashboardFrames? {
        guard joinOnly, canVerify else { return nil }
        let frames = DashboardFrames()
        continuity = MirrorContinuity()
        originalService = nil
        previous = MirrorReport()
        displayWasSelected = false
        consentUptime = nil
        report = previous
        lastSample = 0
        self.endSharing = endSharing
        display = frames
        generation &+= 1
        mirrorTest = true
        patternSnapshot = nil
        startedAt = Date()
        busy = true; stopRequested = false; issue = nil; phase = .selectingDisplay
        return frames
    }

    func displaySelected() {
        guard busy, mirrorTest, display != nil, phase == .selectingDisplay,
              !stopRequested, !displayWasSelected else { return }
        displayWasSelected = true
        consentUptime = uptime()
    }

    private func consentElapsedMS(at event: TimeInterval? = nil) -> Int? {
        guard let consentUptime else { return nil }
        return Int(max(0, (event ?? uptime()) - consentUptime) * 1000)
    }

    func displayReady(_ frames: DashboardFrames) {
        guard display === frames, phase == .selectingDisplay, foreground,
              frames.hasFrame, let plan else { return }
        report?.consentToDisplayMS = consentElapsedMS()
        // Count picker time toward the post-join window. Always verify the SSID after waiting.
        let remaining = settleUntil - uptime()
        let attempt = generation
        guard remaining > 0 else {
            beginAssociationCheck(plan.ssid, endpoint: .dashboard, attempt: attempt)
            return
        }
        phase = .settling
        cancelPoll = schedule(remaining) { [weak self, weak frames] in
            guard let self, self.live(attempt), self.foreground, self.phase == .settling,
                  let frames, self.display === frames, frames.hasFrame else { return }
            self.beginAssociationCheck(plan.ssid, endpoint: .dashboard, attempt: attempt)
        }
    }

    func displayEnded(_ frames: DashboardFrames) {
        guard display === frames else { return }
        stop()
    }

    private func releaseDisplay() {
        if let display, let stats = report {
            var final = stats
            final.updateCapture(display)
            report = final
        }
        cancelRecovery?()
        cancelRecovery = nil
        continuity = nil
        originalService = nil
        let end = endSharing
        endSharing = nil
        let frames = display
        display = nil
        frames?.stop()
        end?()
    }

    func startDashboardPattern() {
        guard joinOnly else { return }
        checkCurrentNetwork(target: .dashboard)
    }

    private func checkCurrentNetwork(target: WiFiCheckTarget?) {
        guard canVerify, let plan else { return }
        mirrorTest = false
        patternSnapshot = nil
        generation &+= 1
        startedAt = Date()
        stopRequested = false; busy = true; issue = nil
        beginAssociationCheck(plan.ssid, endpoint: target, attempt: generation)
    }

    func connect() { connect(navigationOnly: false) }

    // Reuse the normal join and ownership checks, never the mirror test endpoint.
    func joinForNavigation(_ settled: @escaping @MainActor () -> Void) {
        guard !busy else { return }
        navigationSettled = settled
        connect(navigationOnly: true)
        if !busy, let pending = navigationSettled {
            navigationSettled = nil
            pending()
        }
    }

    private func connect(navigationOnly: Bool) {
        guard !busy else { return }
        guard foreground else { issue = .notForeground; return }
        guard available else { issue = .unavailable; return }
        guard let plan else { issue = .invalidPairing; return }
        patternSnapshot = nil
        let endpoint = navigationOnly ? nil : self.endpoint
        guard navigationOnly || joinOnly || endpoint != nil else { issue = .invalidEndpoint; return }
        mirrorTest = false
        generation &+= 1; let attempt = generation
        startedAt = Date()
        stopRequested = false; busy = true; issue = nil; phase = .preparing
        armDeadline(5, attempt: attempt, phase: .preparing) { self.fail(.configurationTimeout) }
        joining.configuredSSIDs { [weak self] configured in
            guard let self, self.live(attempt), self.phase == .preparing else { return }
            if configured.contains(where: { $0.utf8.elementsEqual(plan.ssid.utf8) }) {
                self.ownedSSID = plan.ssid; self.ownsConfiguration = true
            }
            self.phase = .joining; self.pendingApply = true
            self.armDeadline(90, attempt: attempt, phase: .joining) {
                self.stopRequested = true; self.phase = .awaitingSystem; self.issue = .joinPending
            }
            self.joining.apply(plan) { [weak self] outcome in
                guard let self, self.generation == attempt, self.pendingApply else { return }
                self.pendingApply = false; self.cancelTimers()
                if outcome == .applied { self.ownedSSID = plan.ssid; self.ownsConfiguration = true }
                guard !self.stopRequested, self.foreground else {
                    self.busy = false; self.phase = .stopped; self.issue = nil; self.finishNavigationJoin(); return
                }
                switch outcome {
                case .applied, .alreadyAssociated:
                    if outcome == .applied { self.settleUntil = self.uptime() + 5 }
                    self.beginAssociationCheck(plan.ssid, endpoint: endpoint.map(WiFiCheckTarget.manual), attempt: attempt)
                case .denied: self.fail(.denied)
                case .notForeground: self.fail(.notForeground)
                case .unauthorized: self.fail(.unauthorized)
                case .pending: self.fail(.systemPending)
                case .invalidConfiguration, .failed: self.fail(.joinFailed)
                }
            }
        }
    }

    private func beginAssociationCheck(_ ssid: String, endpoint: WiFiCheckTarget?, attempt: UInt64) {
        phase = .association
        armDeadline(30, attempt: attempt, phase: .association) {
            self.fail(self.issue == .differentNetwork ? .differentNetwork : .associationUnavailable)
        }
        observeAssociation(ssid, endpoint: endpoint, attempt: attempt)
    }

    private func observeAssociation(_ ssid: String, endpoint: WiFiCheckTarget?, attempt: UInt64) {
        joining.currentSSID { [weak self] current in
            guard let self, self.live(attempt), self.phase == .association else { return }
            guard current?.utf8.elementsEqual(ssid.utf8) == true else {
                if self.cancelRecovery != nil && current != nil {
                    self.fail(.differentNetwork)
                    return
                }
                self.issue = current == nil ? .associationUnavailable : .differentNetwork
                self.cancelPoll = self.schedule(1) { [weak self] in
                    guard let self, self.live(attempt), self.phase == .association else { return }
                    self.observeAssociation(ssid, endpoint: endpoint, attempt: attempt)
                }
                return
            }
            self.issue = nil
            guard let endpoint else {
                self.cancelTimers(); self.busy = false; self.phase = .associated
                self.finishNavigationJoin()
                return
            }
            switch endpoint {
            case .easyConnect, .dashboard:
                self.phase = .browsing
                self.armDeadline(12, attempt: attempt, phase: .browsing) { self.fail(.discoveryTimeout) }
            case .manual:
                self.beginEndpointCheck(attempt)
            }
            self.checking.start(endpoint, found: { [weak self] in
                guard let self, self.live(attempt), self.phase == .browsing else { return }
                self.beginEndpointCheck(attempt)
            }) { [weak self] outcome in
                guard let self, self.live(attempt), self.phase == .endpoint || self.phase == .browsing else { return }
                self.checking.cancel()
                switch outcome {
                case .reachable, .service:
                    guard self.phase == .endpoint else { self.fail(.browseFailed); return }
                    self.phase = .confirming
                    self.armDeadline(5, attempt: attempt, phase: .confirming) { self.fail(.associationUnavailable) }
                    self.joining.currentSSID { [weak self] current in
                        guard let self, self.live(attempt), self.phase == .confirming else { return }
                        guard current?.utf8.elementsEqual(ssid.utf8) == true else {
                            self.fail(current == nil ? .associationUnavailable : .differentNetwork); return
                        }
                        self.cancelTimers()
                        if case .dashboard = endpoint {
                            guard case .service(let address) = outcome else { self.fail(.unresolved); return }
                            self.beginPattern(address, attempt: attempt)
                        } else {
                            self.busy = false; self.phase = .reachable
                        }
                    }
                case .localNetworkDenied: self.fail(.localNetworkDenied)
                case .multipleServices: self.fail(.multipleServices)
                case .browseFailed: self.fail(.browseFailed)
                case .unexpectedPath: self.fail(.unexpectedPath)
                case .failed: self.fail(.endpointFailed)
                }
            }
        }
    }

    private func beginPattern(_ service: NWEndpoint, attempt: UInt64) {
        if let display, !display.hasFrame { stop(); return }
        if let originalService, originalService != service { fail(.dashboardChanged); return }
        if display != nil { originalService = service }
        guard let configuration = try? EasyConnectTestConfiguration(dashboardService: service, display: display,
                                                                     duration: mirrorDuration, continuity: continuity) else {
            fail(.unresolved); return
        }
        if display != nil, report?.consentToTransportMS == nil {
            report?.consentToTransportMS = consentElapsedMS()
        }
        phase = display == nil ? .pattern : .mirroring
        lastSample = 0
        patternSnapshot = EasyConnectTestSnapshot()
        let delivery = MirrorSnapshotDelivery(mirror: display != nil)
        stopPattern = startPattern(configuration) { [weak self] snapshot in
            delivery.submit(snapshot) { [weak self] snapshot in
                guard let self, self.generation == attempt, self.stopPattern != nil,
                      !self.stopRequested || !snapshot.active else { return }
                if self.mirrorTest {
                    if snapshot.sentFrames > 0, self.report?.consentToVideoWriteMS == nil {
                        self.report?.consentToVideoWriteMS = self.consentElapsedMS(at: snapshot.firstVideoWriteUptime)
                    }
                    let resumed = self.cancelRecovery != nil && snapshot.sentFrames > 0
                    if resumed {
                        self.cancelRecovery?()
                        self.cancelRecovery = nil
                        self.report?.reconnects += 1
                    }
                    let now = self.uptime()
                    let firstWrite = snapshot.sentFrames == 1 && self.patternSnapshot?.sentFrames != 1
                    if resumed || firstWrite || !snapshot.active || snapshot.frames <= 1 || now - self.lastSample >= 1 {
                        self.lastSample = now
                        self.report?.sample(snapshot, previous: self.previous, frames: self.display,
                                            thermalState: ProcessInfo.processInfo.thermalState)
                    } else if snapshot.phase == .streaming && self.patternSnapshot?.phase == .streaming {
                        return
                    }
                }
                self.patternSnapshot = snapshot
                guard !snapshot.active else { return }
                self.stopPattern = nil
                if self.recover(snapshot) { return }
                self.releaseDisplay()
                self.busy = false
                self.phase = snapshot.phase == .completed ? .completed : (snapshot.phase == .stopped ? .stopped : .failed)
                if self.issue == .recoveryTimeout {
                    self.phase = .failed
                    self.report?.state = "Failed"
                    self.report?.reason = WiFiProbeIssue.recoveryTimeout.rawValue
                }
            }
        }
    }

    // One retry for a previously streaming session. Never apply a Wi-Fi profile,
    // request capture consent or extend the original duration during recovery.
    private func recover(_ snapshot: EasyConnectTestSnapshot) -> Bool {
        guard autoRecover, !stopRequested, snapshot.phase == .failed, snapshot.sentFrames > 0,
              snapshot.failure == .connectionLost || snapshot.failure == .sendFailed,
              let display, display.active, let plan, let continuity, var current = report,
              current.reconnectAttempts == 0 else { return false }
        let now = DispatchTime.now()
        let window: Double
        if let deadline = continuity.deadline {
            guard deadline > now + .seconds(2) else { return false }
            window = min(20.0, Double(deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1e9)
        } else {
            guard mirrorDuration == .manual else { return false }
            window = 20
        }
        current.reconnectAttempts += 1
        current.lastInterruption = snapshot.failure?.rawValue
        current.state = "Reconnecting"
        current.reason = nil
        previous = current
        report = current
        generation &+= 1
        let attempt = generation
        phase = .recovering
        patternSnapshot = nil
        cancelRecovery = schedule(window) { [weak self] in
            guard let self, self.live(attempt), self.cancelRecovery != nil else { return }
            self.issue = .recoveryTimeout
            self.stop()
            if !self.busy { self.phase = .failed }
        }
        cancelPoll = schedule(1) { [weak self, weak display] in
            guard let self, self.live(attempt), self.phase == .recovering,
                  let display, display.active, self.display === display else { return }
            self.beginAssociationCheck(plan.ssid, endpoint: .dashboard, attempt: attempt)
        }
        return true
    }

    private func beginEndpointCheck(_ attempt: UInt64) {
        phase = .endpoint
        armDeadline(10, attempt: attempt, phase: .endpoint) { self.fail(.endpointTimeout) }
    }

    func stop() {
        guard canStop else { return }
        stopRequested = true; cancelTimers(); checking.cancel()
        if display != nil {
            report?.state = issue == .recoveryTimeout ? "Failed" : "Stopped"
            report?.reason = issue == .recoveryTimeout ? WiFiProbeIssue.recoveryTimeout.rawValue : "stopped"
        }
        releaseDisplay()
        if let stopPattern {
            phase = .stopping
            stopPattern()
            return
        }
        if pendingApply { phase = .awaitingSystem }
        else { generation &+= 1; busy = false; phase = .stopped; finishNavigationJoin() }
    }

    func setForeground(_ foreground: Bool) {
        guard self.foreground != foreground else { return }
        self.foreground = foreground
        // Only a consented, established display session may follow another app.
        let streaming = patternSnapshot?.phase == .streaming && (patternSnapshot?.sentFrames ?? 0) > 0
        if !foreground && !(display?.active == true && (streaming || cancelRecovery != nil)) { stop() }
    }

    func forgetConfiguration() {
        guard canForget, let ssid = ownedSSID else { return }
        mirrorTest = false
        patternSnapshot = nil
        generation &+= 1; let attempt = generation
        startedAt = Date()
        checking.cancel(); cancelTimers(); stopRequested = false; busy = true; issue = nil; phase = .removing
        armDeadline(5, attempt: attempt, phase: .removing) { self.fail(.removalPending) }
        // Query app-owned configurations immediately before removal. Never remove an arbitrary entered SSID.
        joining.configuredSSIDs { [weak self] configured in
            guard let self, self.live(attempt), self.phase == .removing else { return }
            if configured.contains(where: { $0.utf8.elementsEqual(ssid.utf8) }) {
                self.joining.removeConfiguration(ssid: ssid)
            }
            self.joining.configuredSSIDs { [weak self] remaining in
                guard let self, self.live(attempt), self.phase == .removing else { return }
                guard !remaining.contains(where: { $0.utf8.elementsEqual(ssid.utf8) }) else {
                    self.fail(.removalPending); return
                }
                self.cancelTimers(); self.busy = false; self.ownedSSID = nil; self.ownsConfiguration = false
                self.phase = .removed
            }
        }
    }

    private func live(_ attempt: UInt64) -> Bool { generation == attempt && busy && !stopRequested }

    private func fail(_ issue: WiFiProbeIssue) {
        if display != nil {
            report?.state = "Failed"
            report?.reason = issue.rawValue
        }
        cancelTimers(); checking.cancel(); self.issue = issue; phase = .failed; busy = false
        releaseDisplay()
        generation &+= 1
        finishNavigationJoin()
    }

    private func armDeadline(_ seconds: TimeInterval, attempt: UInt64, phase: WiFiProbePhase,
                             expired: @escaping @MainActor () -> Void) {
        cancelDeadline?()
        cancelDeadline = schedule(seconds) { [weak self] in
            guard let self, self.live(attempt), self.phase == phase else { return }; expired()
        }
    }

    private func cancelTimers() { cancelDeadline?(); cancelPoll?(); cancelDeadline = nil; cancelPoll = nil }

    static func liveSchedule(_ seconds: TimeInterval, _ action: @escaping @MainActor () -> Void) -> (() -> Void) {
        let task = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            action()
        }
        return { task.cancel() }
    }
}
