# Security and privacy

## Consent and credentials

The app processes [pairing](PAIRING_WIFI.md) locally. It uses the camera for user-initiated scanning and parses the pairing URL without fetching it. The selected network and credential remain in process memory. Installing a persistent hotspot configuration allows iOS to store Wi-Fi credentials. Stop cannot retract a system Wi-Fi request already submitted. Forget operates only on a confirmed app-owned profile and cannot guarantee restoration of a previous network.

The system picker controls screen access. The app disables microphone and camera sharing and requests no audio. Full-display video can expose notifications, destinations and other apps. Use neutral content for testing. No recording or raw screen evidence belongs in the repository.

## Distinct transmission modes

| Mode | Destination and protection |
|---|---|
| Metadata | In-memory counters. No video transmission. |
| [Mac receiver](CAPTURE_RECEIVER.md) | Explicit private IPv4 endpoint, TLS, one-run certificate pin and token. Optional preview is visible on the receiving Mac. |
| [HELLO](PAIRING_WIFI.md#hello-450nk-dashboard-test) | Generated pixels over EasyConnect. No capture consent requested. |
| [Live display](PAIRING_WIFI.md#gate-5-parked-display-test) | User-approved screen video over EasyConnect. No application-layer encryption or authenticated receiver identity. |

The dashboard path requires Wi-Fi, checks the paired SSID before and after discovery, validates the resolved private IPv4 address and accepts callbacks from that peer. These checks cannot rule out impersonation. The [legacy client profile](LEGACY_IDENTITY.md) is an interoperability mechanism. It does not protect the screen stream from the receiver or establish trust in the motorcycle.

An explicit opt-in permits one automatic recovery attempt with the existing capture grant. The original time limit remains in effect. The app requires the original service, SSID and address. During recovery the system sharing indicator can remain on, and the latest screen can be delivered when the transport returns. Stop, lock-induced capture loss or a revoked grant require a new user-initiated session.

## Export and evidence

[MirrorReport](../../OpenCFMoto/Network/WiFiConnectionModel.swift) explicitly selects aggregate counts, rates, thermal labels, timings and app-defined status fields. After teardown, **Export Diagnostics** opens the exact JSON as a read-only preview. **Done** closes it. **Share JSON** explicitly opens the iOS share sheet with the same text. Schema version 1 retains up to 26 original allowed fields and adds `schemaVersion`. Absent optional fields are omitted. It excludes absolute timestamps and private payloads. **Clear Diagnostics** ends in-memory retention and cannot remove external copies. The report also ends on replacement or process exit. The share target controls its copy. Never export arbitrary error text, raw protocol bytes, network identifiers, private keys, receiver codes, QR payloads, location or image data. The current [test guide](../product/TESTING_GUIDE.md) includes a separate share-sheet check. Host serialization tests do not establish device behavior.
