import Foundation

public enum WiFiPlanError: String, Error, Sendable {
    case invalidSSID, missingMode, unsupportedMode, missingAuthentication, unsupportedAuthentication, invalidPassphrase, invalidEndpoint
}

public struct WiFiJoinPlan: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let ssid: String
    public let passphrase: String
    public let authentication: String
    public let joinOnce = false

    public init(payload: String) throws {
        let pairing = try PairingConfiguration.parse(payload)
        // Keep the legacy parser unchanged, but never join an SSID it silently normalized.
        let item = URLComponents(string: payload)?.percentEncodedQueryItems?.last { item in
            item.name.replacingOccurrences(of: "+", with: " ").removingPercentEncoding?
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "ssid"
        }
        guard let ssid = item?.value?.replacingOccurrences(of: "+", with: " ").removingPercentEncoding,
              ssid.utf8.elementsEqual(pairing.ssid.utf8) else { throw WiFiPlanError.invalidSSID }
        try self.init(pairing: pairing)
    }

    public init(pairing: PairingConfiguration) throws {
        guard let action = pairing.action, action != 0 else { throw WiFiPlanError.missingMode }
        // AP bits may coexist with advertised P2P/BT support. Never select those transports implicitly.
        let knownBits: UInt32 = 1 | 2 | 8 | 64 | 128
        guard action & ~knownBits == 0, action & 128 == 0, action & 3 != 0 else {
            throw WiFiPlanError.unsupportedMode
        }
        guard let authentication = pairing.authentication, !authentication.isEmpty else {
            throw WiFiPlanError.missingAuthentication
        }
        let normalized: String
        switch authentication.lowercased() {
        // The 450NK QR reports WPA. Only use the password-based personal configuration below.
        case "wpa", "wpa-psk", "wpa_psk", "wpapsk", "wpa psk": normalized = "wpa-psk"
        case "wpa2-psk", "wpa2_psk", "wpa2psk", "wpa2 psk": normalized = "wpa2-psk"
        default: throw WiFiPlanError.unsupportedAuthentication
        }
        let bytes = pairing.password.utf8
        let ascii = bytes.allSatisfy { (32...126).contains($0) }
        guard ascii && (8...63).contains(bytes.count) else {
            throw WiFiPlanError.invalidPassphrase
        }
        ssid = pairing.ssid; passphrase = pairing.password; self.authentication = normalized
    }

    public var description: String { "WiFiJoinPlan(credentials: redacted, mode: ordinaryAP, persistent: true)" }
    public var debugDescription: String { description }
}

public struct WiFiProbeEndpoint: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let host: String
    public let port: UInt16

    public init(host: String, port: UInt16 = 10930) throws {
        guard host.utf8.count <= 15, port > 0 else { throw WiFiPlanError.invalidEndpoint }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { throw WiFiPlanError.invalidEndpoint }
        let octets = parts.compactMap { UInt8($0) }
        guard octets.count == 4, zip(parts, octets).allSatisfy({ String($0.1) == $0.0 }) else {
            throw WiFiPlanError.invalidEndpoint
        }
        let isPrivate = octets[0] == 10 || (octets[0] == 172 && (16...31).contains(octets[1])) ||
            (octets[0] == 192 && octets[1] == 168)
        guard isPrivate, octets[3] != 0, octets[3] != 255 else { throw WiFiPlanError.invalidEndpoint }
        self.host = host; self.port = port
    }

    public var description: String { "WiFiProbeEndpoint(address: redacted)" }
    public var debugDescription: String { description }
}
