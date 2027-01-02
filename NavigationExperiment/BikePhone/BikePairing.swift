import OpenCFMotoCore
import Foundation
import Network
import Observation

@MainActor @Observable
final class BikePairing {
    private(set) var status = "Scan the dashboard QR code to pair."
    private(set) var busy = false
    private(set) var paired = false

    @ObservationIgnored private let joining = AppleWiFiJoining()
    @ObservationIgnored private let checking = AppleWiFiEndpointCheck()
    @ObservationIgnored private var plan: WiFiJoinPlan?
    @ObservationIgnored private var generation: UInt64 = 0
    @ObservationIgnored private var deadline: Task<Void, Never>?
    private(set) var revision = 0
    @ObservationIgnored private var settleUntil: ContinuousClock.Instant?
    @ObservationIgnored private var applying = false

    // Scanning only validates and stores the plan in memory.
    func importPairing(_ payload: String) {
        guard !busy else { return }
        invalidate()
        revision &+= 1
        plan = try? WiFiJoinPlan(payload: payload)
        paired = plan != nil
        status = paired ? "Pairing ready. Join Wi-Fi to continue." : "Invalid pairing QR code."
    }

    func stop() {
        invalidate()
        // An outstanding system join cannot be cancelled. Keep the gate until it returns.
        busy = applying
        status = applying ? "Waiting for system join." : "Stopped."
    }

    func connect() {
        guard !busy, let plan else { return }
        guard joining.available else { status = "Wi-Fi joining unavailable."; return }
        invalidate()
        let attempt = generation
        busy = true
        applying = true
        status = "Joining Wi-Fi…"
        deadline = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(90)) } catch { return }
            guard let self, self.generation == attempt else { return }
            self.status = "System join is still pending."
        }
        joining.apply(plan) { [weak self] outcome in
            guard let self else { return }
            self.applying = false
            guard self.generation == attempt else { self.busy = false; return }
            self.deadline?.cancel()
            self.busy = false
            switch outcome {
            case .applied:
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

    func verify(_ completion: @escaping @MainActor (NWEndpoint) -> Void) {
        guard !busy, let plan else { return }
        invalidate()
        let attempt = generation
        busy = true
        if let settleUntil, settleUntil > .now {
            status = "Waiting for Wi-Fi to settle…"
            deadline = Task { @MainActor [weak self] in
                do { try await Task.sleep(until: settleUntil, clock: .continuous) } catch { return }
                guard let self, self.live(attempt) else { return }
                self.check(plan, attempt: attempt, completion: completion)
            }
        } else {
            check(plan, attempt: attempt, completion: completion)
        }
    }

    private func check(_ plan: WiFiJoinPlan, attempt: UInt64,
                       completion: @escaping @MainActor (NWEndpoint) -> Void) {
        status = "Checking Wi-Fi and dashboard…"
        deadline = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
            guard let self, self.live(attempt) else { return }
            self.finish("Dashboard verification timed out.")
        }
        joining.currentSSID { [weak self] current in
            guard let self, self.live(attempt) else { return }
            guard current?.utf8.elementsEqual(plan.ssid.utf8) == true else {
                self.finish("Current Wi-Fi does not match pairing or could not be verified.")
                return
            }
            self.checking.start(.dashboard, found: {}) { [weak self] outcome in
                guard let self, self.live(attempt) else { return }
                switch outcome {
                case .service(let endpoint):
                    // Check association again after discovery.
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
