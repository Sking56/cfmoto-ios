# Product requirements

Source: CFMoto_IOS_MVP_V1.md; iOS 27+, Swift/SwiftUI, physical iPhone, CFMoto 450NK only. These are requirements, not capability claims.

| ID | Requirement | Implementation / test / verification |
|---|---|---|
| REQ-PAIR-001 | Parse or receive sanitized MotoPlay pairing configuration | Classic pairing parser, WiFiJoinPlan and PairingView. [Import and scanner tests](verification/PAIRING_WIFI.md#local-integration) plus owner-confirmed WPA pairing on the 450NK. Signed QR scanner path needs a separate check. |
| REQ-NET-001 | Join the bike Wi-Fi with user consent | [Wi-Fi setup](PAIRING_WIFI.md) and [observed SSID verification](HARDWARE_INTEGRATION.md#wifi-phone-001-existing-network-verified). The initial join appeared to freeze. Fresh join timing and profile removal still need device checks. |
| REQ-NET-002 | Establish bounded, Wi-Fi-scoped local transport | Wi-Fi discovery and peer-bound callbacks. [Endpoint reached](HARDWARE_INTEGRATION.md#wifi-phone-002-easyconnect-endpoint-reached) and [physical video](HARDWARE_INTEGRATION.md#ec-bike-008-first-visible-450nk-pattern) on the 450NK. |
| REQ-NET-003 | Preserve available cellular navigation connectivity | Pending field test |
| REQ-PROJ-001 | Negotiate the EasyConnect projection session | EasyConnectTestSession and the five-step dashboard profile. [Gate 4 lifecycle](HARDWARE_INTEGRATION.md#ec-bike-009-gate-4-lifecycle-confirmation) at 7f7963a. [Repeated start fix](HARDWARE_INTEGRATION.md#ec-bike-012-intermittent-repeated-media-start) at a413f61 awaits a short device retest. |
| REQ-PROJ-005 | Transmit captured display frames to an established session | [Live Waze projection](HARDWARE_INTEGRATION.md#ec-bike-010-first-live-waze-projection) at 800 × 400 and [stop and restart](HARDWARE_INTEGRATION.md#ec-bike-011-gate-5-live-lifecycle-confirmation). Gate 5 checkpoint efbf6d5. |
| REQ-CAP-001 | Obtain explicit full-display capture consent | ScreenCaptureProbe system picker. [Capture review](verification/CAPTURE_PROBE.md) and [phone results](verification/GATE_3_READINESS.md) at Gate 3 checkpoint 5c3df6f. |
| REQ-CAP-002 | Continue capture when navigation app becomes foreground | [Waze on TFT](HARDWARE_INTEGRATION.md#ec-bike-010-first-live-waze-projection) and [Mac receiver tests](verification/GATE_3_READINESS.md). Lock ends sharing. |
| REQ-VID-001 | Encode negotiated video without unnecessary compositing | VideoToolbox H.264, Annex B and bounded frame queues. [Independent synthetic decode](verification/GATE_2_HOST.md) and [upright physical navigation](HARDWARE_INTEGRATION.md#ec-bike-010-first-live-waze-projection). |
| REQ-REC-001 | Handle interruptions and bounded reconnect without crash | [Manual restarts](HARDWARE_INTEGRATION.md#ec-bike-013-five-minute-projection-and-first-connection-delay) confirmed. Opt-in automatic retry and cancellation covered by model tests. [Physical test pending](../product/TESTING_GUIDE.md#parked-checks) |
| REQ-LOG-001 | Report FPS, bitrate, drops, queue, reconnects, duration and thermal state | Session counters, average rates and sampled thermal state implemented. [Definitions](PAIRING_WIFI.md#gate-6-diagnostics-and-recovery) |
| REQ-LOG-002 | Exclude secrets, screen content, destinations and tokens from diagnostics | Allowlisted JSON summary tested with synthetic sensitive values. Device export check pending |
| REQ-TEST-001 | Test protocol behavior independently using Dash Simulator | [Original socket and decoder tests](verification/GATE_2_HOST.md), [EasyConnect dashboard simulator](EASYCONNECT_SIMULATOR.md) and [pattern on hardware](HARDWARE_INTEGRATION.md#ec-bike-008-first-visible-450nk-pattern). |
| REQ-TEST-002 | Verify fresh-checkout build and automated tests | [Clean local verification](verification/GATE_6_HOST.md#integrated-startup-build) on 6c11261 with Xcode 27. Release revision and signed installation still need verification. |
| REQ-TEST-003 | Sustain full projection for at least 30 minutes | Physical endurance remains unverified. The [30-minute Mac run](verification/GATE_6_HOST.md#30-minute-mac-endurance-result) passed on a413f61 for host transport and video only. |
| REQ-DOC-001 | Maintain research, requirements, architecture, decisions and evidence | [Engineering index](README.md), [device evidence](HARDWARE_INTEGRATION.md) and [project status](STATUS.md). |
| REQ-DOC-002 | Advertise only verified product behavior | [Tester guides](../product/README.md) separate observed compatibility from outstanding device checks. TesterGuideTests checks key control names. |
| REQ-GIT-001 | Preserve meaningful commits, review/merge records and gate tags | Checkpoints mvp-gate-0 through mvp-gate-5. [Gate 6 work](MVP_TASKS.md) remains on its development branch. |

Non-goals: CAN/OBD, telemetry/HUD, Apple CarPlay, input injection, handlebar controls, audio routing, extra motorcycle models, production App Store release, and legacy iOS support.

Core implementation/host tests were introduced by `7a377f0e06dee79c989609bdd87e0c1df868bf11`; [Gate 1 host evidence](verification/GATE_1_HOST.md) records its fresh-checkout results and limitations. Later implementation must replace each Pending cell with implementation path, named test, verification record, and introducing/merge SHA. Hardware criteria may not be substituted with simulator success.
