import OpenCFMotoCore
import Foundation
import Network
import Observation
#if SWIFT_PACKAGE
// The SwiftPM test target compiles this same file against its injected Wi-Fi fakes.
@testable import WiFiConnection
#endif

@available(macOS 14, *)
@MainActor @Observable
final class BikePairing {
    private(set) var status = "Scan the dashboard QR code to pair."
    private(set) var busy = false
    private(set) var paired = false

    @ObservationIgnored private let joining: any WiFiJoining
    @ObservationIgnored private let checking: any WiFiEndpointChecking

    init(joining: any WiFiJoining, checking: any WiFiEndpointChecking) {
        self.joining = joining
        self.checking = checking
    }

    #if os(iOS)
    convenience init() {
        self.init(joining: AppleWiFiJoining(), checking: AppleWiFiEndpointCheck())
    }
    #endif
    @ObservationIgnored private var sharedWiFi: WiFiConnectionModel?

    var canScan: Bool { !busy && (sharedWiFi?.canImport ?? true) }

    func useSharedPairing(_ wifi: WiFiConnectionModel) {
        guard !busy, !wifi.busy else { return }
        sharedWiFi = wifi
        setPlan(wifi.plan)
        if !paired { status = "Scan the dashboard QR code to pair." }
    }

    @ObservationIgnored private var plan: WiFiJoinPlan?
    @ObservationIgnored private var generation: UInt64 = 0
    @ObservationIgnored private var deadline: Task<Void, Never>?
    private(set) var revision = 0
    @ObservationIgnored private var settleUntil: ContinuousClock.Instant?
    @ObservationIgnored private var applying = false
    @ObservationIgnored private var joinedRecently = false

    // Scanning only validates and stores the plan in memory.
    func importPairing(_ payload: String) {
        guard canScan else { return }
        if let sharedWiFi {
            sharedWiFi.importPairing(payload)
            setPlan(sharedWiFi.plan)
        } else {
            setPlan(try? WiFiJoinPlan(payload: payload))
        }
    }

    private func setPlan(_ next: WiFiJoinPlan?) {
        invalidate()
        settleUntil = nil
        joinedRecently = false
        revision &+= 1
        plan = next
        paired = plan != nil
        status = paired ? "Tap Join Wi-Fi, or verify the dashboard if already connected." : "Invalid pairing QR code. Scan the dashboard QR code again."
    }

    func stop() {
        invalidate()
        // An outstanding system join cannot be cancelled. Keep the gate until it returns.
        if applying { sharedWiFi?.stop() }
        busy = applying
        status = applying ? "Waiting for system join." : "Stopped."
    }

    func connect() {
        guard !busy, let plan, sharedWiFi?.busy != true else { return }
        guard joining.available else { status = "Wi-Fi joining unavailable."; return }
        invalidate()
        let attempt = generation
        busy = true
        applying = true
        joinedRecently = false
        settleUntil = nil
        status = "Joining Wi-Fi…"
        deadline = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(90)) } catch { return }
            guard let self, self.generation == attempt else { return }
            self.status = "System join is still pending."
        }
        if let wifi = sharedWiFi {
            wifi.joinForNavigation { [weak self, weak wifi] in
                guard let self, let wifi else { return }
                self.applying = false
                self.busy = false
                self.deadline?.cancel()
                guard self.generation == attempt else { self.status = "Stopped."; return }
                if wifi.phase == .associated {
                    self.settleUntil = .now + .seconds(5)
                    self.joinedRecently = true
                    self.status = "Joined. Verify the dashboard to continue."
                } else {
                    self.status = wifi.issue?.rawValue ?? "Wi-Fi join stopped."
                }
            }
            return
        }
        joining.apply(plan) { [weak self] outcome in
            guard let self else { return }
            self.applying = false
            guard self.generation == attempt else { self.busy = false; return }
            self.deadline?.cancel()
            self.busy = false
            switch outcome {
            case .applied:
                self.joinedRecently = true
                self.settleUntil = .now + .seconds(5)
                self.status = "Join accepted. Verify the dashboard to continue."
            case .alreadyAssociated:
                self.status = "Joined. Verify the dashboard to continue."
            case .denied: self.status = "Wi-Fi join declined."
            case .notForeground: self.status = "Return to the app before joining."
            case .unauthorized: self.status = "Wi-Fi capability is not authorized."
            case .pending: self.status = "Another system join is pending."
            case .invalidConfiguration, .failed: self.status = "Wi-Fi join failed."
            }
        }
    }

    func verify(recovering: Bool = false, _ completion: @escaping @MainActor (NWEndpoint) -> Void) {
        guard !busy, let plan else { return }
        invalidate()
        let attempt = generation
        busy = true
        // Consume the join allowance once. Recovery must never wait for another SSID.
        let waitForDifferentSSID = joinedRecently && !recovering
        joinedRecently = false
        if let settleUntil, settleUntil > .now {
            status = "Waiting for Wi-Fi to settle…"
            deadline = Task { @MainActor [weak self] in
                do { try await Task.sleep(until: settleUntil, clock: .continuous) } catch { return }
                guard let self, self.live(attempt) else { return }
                self.check(plan, attempt: attempt, waitForDifferentSSID: waitForDifferentSSID, completion: completion)
            }
        } else {
            check(plan, attempt: attempt, waitForDifferentSSID: waitForDifferentSSID, completion: completion)
        }
    }

    private func check(_ plan: WiFiJoinPlan, attempt: UInt64, waitForDifferentSSID: Bool,
                       completion: @escaping @MainActor (NWEndpoint) -> Void) {
        status = "Checking Wi-Fi and dashboard…"
        // One deadline covers association, discovery and the final SSID read.
        deadline = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
            guard let self, self.live(attempt) else { return }
            self.finish("Dashboard verification timed out.")
        }
        pollAssociation(plan, attempt: attempt, waitForDifferentSSID: waitForDifferentSSID,
                        completion: completion)
    }

    private func pollAssociation(_ plan: WiFiJoinPlan, attempt: UInt64, waitForDifferentSSID: Bool,
                                 completion: @escaping @MainActor (NWEndpoint) -> Void) {
        joining.currentSSID { [weak self] current in
            guard let self, self.live(attempt) else { return }
            guard current?.utf8.elementsEqual(plan.ssid.utf8) == true else {
                guard current == nil || waitForDifferentSSID else {
                    self.finish("Current Wi-Fi does not match pairing.")
                    return
                }
                // Keep the original deadline running while waiting for association.
                Task { @MainActor [weak self] in
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    guard let self, self.live(attempt) else { return }
                    self.pollAssociation(plan, attempt: attempt, waitForDifferentSSID: waitForDifferentSSID,
                                         completion: completion)
                }
                return
            }
            self.checking.start(.dashboard, found: {}) { [weak self] outcome in
                guard let self, self.live(attempt) else { return }
                switch outcome {
                case .service(let endpoint):
                    // Discovery is not sufficient. Never retry a failed final SSID check.
                    self.joining.currentSSID { [weak self] current in
                        guard let self, self.live(attempt) else { return }
                        guard current?.utf8.elementsEqual(plan.ssid.utf8) == true else {
                            self.finish("Wi-Fi changed or could not be verified.")
                            return
                        }
                        self.finish("Dashboard verified.")
                        completion(endpoint)
                    }
                case .multipleServices: self.finish("Multiple dashboards found.")
                case .localNetworkDenied: self.finish("Local Network access denied.")
                default: self.finish("Dashboard discovery failed.")
                }
            }
        }
    }

    private func live(_ attempt: UInt64) -> Bool { busy && generation == attempt }

    private func finish(_ message: String) {
        invalidate()
        busy = false
        status = message
    }

    private func invalidate() {
        generation &+= 1
        deadline?.cancel()
        deadline = nil
        checking.cancel()
    }
}
