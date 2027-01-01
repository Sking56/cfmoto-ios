import Foundation
import Network
#if canImport(OpenCFMotoCore)
import OpenCFMotoCore
#endif
#if os(iOS)
import NetworkExtension

@MainActor
final class AppleWiFiJoining: WiFiJoining {
    private let queries = DispatchQueue(label: "org.opencfmoto.wifi-queries")
    private let joins = DispatchQueue(label: "org.opencfmoto.wifi-join")

    var available: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        true
        #endif
    }

    func configuredSSIDs(_ completion: @escaping @MainActor ([String]) -> Void) {
        queries.async {
            NEHotspotConfigurationManager.shared.getConfiguredSSIDs { ssids in
                Task { @MainActor in completion(ssids) }
            }
        }
    }

    func apply(_ plan: WiFiJoinPlan, completion: @escaping @MainActor (WiFiJoinOutcome) -> Void) {
        // Keep system calls off the UI thread and independent of slow SSID reads.
        joins.async { Self.submit(plan, completion: completion) }
    }

    private nonisolated static func submit(_ plan: WiFiJoinPlan, completion: @escaping @MainActor (WiFiJoinOutcome) -> Void) {
        let configuration = NEHotspotConfiguration(ssid: plan.ssid, passphrase: plan.passphrase, isWEP: false)
        configuration.joinOnce = plan.joinOnce
        NEHotspotConfigurationManager.shared.apply(configuration) { error in
            let outcome: WiFiJoinOutcome
            if let error {
                let value = error as NSError
                if value.domain == NEHotspotConfigurationErrorDomain,
                   let code = NEHotspotConfigurationError(rawValue: value.code) {
                    outcome = switch code {
                    case .alreadyAssociated: .alreadyAssociated
                    case .userDenied: .denied
                    case .applicationIsNotInForeground: .notForeground
                    case .userUnauthorized, .systemDenied: .unauthorized
                    case .pending: .pending
                    case .invalid, .invalidSSID, .invalidWPAPassphrase, .invalidWEPPassphrase,
                         .invalidEAPSettings, .invalidHS20Settings, .invalidHS20DomainName, .joinOnceNotSupported:
                        .invalidConfiguration
                    default: .failed
                    }
                } else { outcome = .failed }
            } else { outcome = .applied }
            Task { @MainActor in completion(outcome) }
        }
    }

    func currentSSID(_ completion: @escaping @MainActor (String?) -> Void) {
        queries.async {
            NEHotspotNetwork.fetchCurrent { network in
                let ssid = network?.ssid
                Task { @MainActor in completion(ssid) }
            }
        }
    }

    func removeConfiguration(ssid: String) {
        // Serialize with the subsequent removal confirmation query.
        queries.async { NEHotspotConfigurationManager.shared.removeConfiguration(forSSID: ssid) }
    }
}
#endif

// A bounded, zero-payload TCP check, not wake/negotiation/authentication or a persistent connection.
@MainActor
final class AppleWiFiEndpointCheck: WiFiEndpointChecking {
    private var connection: NWConnection?
    private var generation: UInt64 = 0
    private let queue = DispatchQueue(label: "org.opencfmoto.wifi-endpoint-check")

    static func parameters() -> NWParameters {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .wifi
        parameters.includePeerToPeer = false
        return parameters
    }

    func start(_ endpoint: WiFiProbeEndpoint, completion: @escaping @MainActor (WiFiEndpointOutcome) -> Void) {
        cancel(); let attempt = generation
        guard let address = IPv4Address(endpoint.host), let port = NWEndpoint.Port(rawValue: endpoint.port) else {
            completion(.failed); return
        }
        let connection = NWConnection(host: .ipv4(address), port: port, using: Self.parameters())
        self.connection = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            let outcome: WiFiEndpointOutcome?
            switch state {
            case .ready: outcome = connection?.currentPath?.usesInterfaceType(.wifi) == true ? .reachable : .unexpectedPath
            case .waiting where connection?.currentPath?.unsatisfiedReason == .localNetworkDenied: outcome = .localNetworkDenied
            case .failed, .cancelled: outcome = .failed
            default: outcome = nil
            }
            guard let outcome else { return }
            Task { @MainActor in
                guard let self, self.generation == attempt, self.connection != nil else { return }
                self.cancel(); completion(outcome)
            }
        }
        connection.start(queue: queue)
    }

    func cancel() {
        generation &+= 1
        connection?.stateUpdateHandler = nil; connection?.cancel(); connection = nil
    }
}
