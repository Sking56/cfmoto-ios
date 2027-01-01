import Combine
import Foundation
#if canImport(OpenCFMotoCore)
import OpenCFMotoCore
#endif

enum WiFiJoinOutcome: Sendable { case applied, alreadyAssociated, denied, invalidConfiguration, notForeground, unauthorized, pending, failed }
enum WiFiEndpointOutcome: Sendable { case reachable, localNetworkDenied, unexpectedPath, failed }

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
    func start(_ endpoint: WiFiProbeEndpoint, completion: @escaping @MainActor (WiFiEndpointOutcome) -> Void)
    func cancel()
}

enum WiFiProbePhase: String {
    case idle = "Idle", preparing = "Preparing", joining = "Joining"
    case awaitingSystem = "Waiting for system join result"
    case association = "Checking Wi-Fi", endpoint = "Checking endpoint"
    case confirming = "Confirming Wi-Fi", associated = "Wi-Fi verified"
    case reachable = "Endpoint check passed", stopped = "Stopped", failed = "Failed"
    case removing = "Removing app configuration", removed = "App configuration removed"
}

enum WiFiProbeIssue: String {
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
    private(set) var startedAt = Date()
    @Published private(set) var ownsConfiguration = false
    @Published var endpointInput = ""
    private var plan: WiFiJoinPlan?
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

    init(joining: any WiFiJoining, checking: any WiFiEndpointChecking,
         schedule: @escaping Scheduler = WiFiConnectionModel.liveSchedule) {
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
        authenticationHint = nil
        plan = nil; pairedSSID = nil; hasPairing = false; issue = nil; phase = .idle
    }

    func reportInputIssue(_ issue: WiFiProbeIssue) {
        guard !busy else { return }; self.issue = issue
    }

    func verifyCurrentWiFi() {
        guard canVerify, let plan else { return }
        generation &+= 1
        startedAt = Date()
        stopRequested = false; busy = true; issue = nil
        beginAssociationCheck(plan.ssid, endpoint: nil, attempt: generation)
    }

    func connect() {
        guard !busy else { return }
        guard foreground else { issue = .notForeground; return }
        guard available else { issue = .unavailable; return }
        guard let plan else { issue = .invalidPairing; return }
        let endpoint = self.endpoint
        guard joinOnly || endpoint != nil else { issue = .invalidEndpoint; return }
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
                    self.busy = false; self.phase = .stopped; self.issue = nil; return
                }
                switch outcome {
                case .applied, .alreadyAssociated:
                    self.beginAssociationCheck(plan.ssid, endpoint: endpoint, attempt: attempt)
                case .denied: self.fail(.denied)
                case .notForeground: self.fail(.notForeground)
                case .unauthorized: self.fail(.unauthorized)
                case .pending: self.fail(.systemPending)
                case .invalidConfiguration, .failed: self.fail(.joinFailed)
                }
            }
        }
    }

    private func beginAssociationCheck(_ ssid: String, endpoint: WiFiProbeEndpoint?, attempt: UInt64) {
        phase = .association
        armDeadline(30, attempt: attempt, phase: .association) {
            self.fail(self.issue == .differentNetwork ? .differentNetwork : .associationUnavailable)
        }
        observeAssociation(ssid, endpoint: endpoint, attempt: attempt)
    }

    private func observeAssociation(_ ssid: String, endpoint: WiFiProbeEndpoint?, attempt: UInt64) {
        joining.currentSSID { [weak self] current in
            guard let self, self.live(attempt), self.phase == .association else { return }
            guard current?.utf8.elementsEqual(ssid.utf8) == true else {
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
                return
            }
            self.phase = .endpoint
            self.armDeadline(10, attempt: attempt, phase: .endpoint) { self.fail(.endpointTimeout) }
            self.checking.start(endpoint) { [weak self] outcome in
                guard let self, self.live(attempt), self.phase == .endpoint else { return }
                self.checking.cancel()
                switch outcome {
                case .reachable:
                    self.phase = .confirming
                    self.armDeadline(5, attempt: attempt, phase: .confirming) { self.fail(.associationUnavailable) }
                    self.joining.currentSSID { [weak self] current in
                        guard let self, self.live(attempt), self.phase == .confirming else { return }
                        guard current?.utf8.elementsEqual(ssid.utf8) == true else {
                            self.fail(current == nil ? .associationUnavailable : .differentNetwork); return
                        }
                        self.cancelTimers(); self.busy = false; self.phase = .reachable
                    }
                case .localNetworkDenied: self.fail(.localNetworkDenied)
                case .unexpectedPath: self.fail(.unexpectedPath)
                case .failed: self.fail(.endpointFailed)
                }
            }
        }
    }

    func stop() {
        guard canStop else { return }
        stopRequested = true; cancelTimers(); checking.cancel()
        if pendingApply { phase = .awaitingSystem }
        else { generation &+= 1; busy = false; phase = .stopped }
    }

    func setForeground(_ foreground: Bool) {
        guard self.foreground != foreground else { return }
        self.foreground = foreground
        if !foreground { stop() }
    }

    func forgetConfiguration() {
        guard canForget, let ssid = ownedSSID else { return }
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
        cancelTimers(); checking.cancel(); self.issue = issue; phase = .failed; busy = false
        generation &+= 1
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
