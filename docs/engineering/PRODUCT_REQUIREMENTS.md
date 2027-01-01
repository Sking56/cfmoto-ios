# Product requirements

Source: CFMoto_IOS_MVP_V1.md; iOS 27+, Swift/SwiftUI, physical iPhone, CFMoto 450NK only. These are requirements, not capability claims.

| ID | Requirement | Implementation / test / verification |
|---|---|---|
| REQ-PAIR-001 | Parse or receive sanitized MotoPlay pairing configuration | Unchanged classic parser plus reviewed WiFiJoinPlan import boundary/PairingView local entry and explicit QR scanner; 29 Wi-Fi policy/model tests and synthetic import/UI checks PASS. Approved 84d3e74, primary merge 4fb9bb2; [evidence](verification/PAIRING_WIFI.md#local-integration). Actual signed camera/QR behavior pending |
| REQ-NET-001 | Join the bike Wi-Fi with user consent | Reviewed foreground WiFiConnectionModel/AppleWiFiJoining persistent ordinary-AP setup, separate SSID/probe checks, Stop and app-owned cleanup; policy/model/unsigned-native checks PASS at 84d3e74, merge 4fb9bb2. Actual signing/association/SSID/profile and 450NK acceptance pending; [scope](PAIRING_WIFI.md) |
| REQ-NET-002 | Establish bounded, Wi-Fi-scoped local transport | Reviewed foreground zero-payload AppleWiFiEndpointCheck with explicit private endpoint, Wi-Fi requirement and peer-to-peer exclusion; native-parameter/model checks PASS. This is not wake/callback/projection transport or authentication; physical path/privacy and production bike session pending; [evidence](verification/PAIRING_WIFI.md) |
| REQ-NET-003 | Preserve available cellular navigation connectivity | Pending field test |
| REQ-PROJ-001 | Negotiate the EasyConnect projection session | Core codecs/Negotiator/SessionStateMachine and synthetic host handshake implemented; compiles in native app; identity/phone transport/hardware verification pending |
| REQ-PROJ-005 | Transmit captured display frames to an established session | Pending hardware |
| REQ-CAP-001 | Obtain explicit full-display capture consent | Local ScreenCaptureProbe/system picker and generation-state tests independently approved/verified at 73b4857; [exact checks](verification/CAPTURE_PROBE.md), [boundary](CAPTURE_PROBE.md); owner reports phone installation/increasing metadata and Full Display selection with Google Maps in [phone records](HARDWARE_INTEGRATION.md#cap-phone-002-panning-and-system-stop); detailed consent/cancel and installed signed values not confirmed; no independent map-content verification |
| REQ-CAP-002 | Continue capture when navigation app becomes foreground | Pending physical iPhone |
| REQ-VID-001 | Encode negotiated video without unnecessary compositing | OpenCFMoto/Video synthetic source/H264Encoder/AnnexB/FrameQueue; 7 video tests and receiver decode/native compile independently PASS on 603be12; [evidence](verification/GATE_2_HOST.md); real capture/device behavior pending |
| REQ-REC-001 | Handle interruptions and bounded reconnect without crash | Opt-in single retry and cancellation covered by model tests. [Physical test pending](../product/TESTING_GUIDE.md#parked-checks) |
| REQ-LOG-001 | Report FPS, bitrate, drops, queue, reconnects, duration and thermal state | Session counters, average rates and sampled thermal state implemented. [Definitions](PAIRING_WIFI.md#gate-6-diagnostics-and-recovery) |
| REQ-LOG-002 | Exclude secrets, screen content, destinations and tokens from diagnostics | Allowlisted JSON summary tested with synthetic sensitive values. Device export check pending |
| REQ-TEST-001 | Test protocol behavior independently using Dash Simulator | Tools/DashSimulator/dash_simulator.py, verify_gate2.py and VideoInspector; 14 legacy sockets, 2 decoded-video cases and 4 inspector rejects independently PASS on 603be12; [evidence](verification/GATE_2_HOST.md); device integration pending |
| REQ-TEST-002 | Verify fresh-checkout build and automated tests | Portable/host and native simulator build/analyze/launch independently PASS on 603be12 with Xcode 27; static review approved; [evidence](verification/GATE_2_HOST.md); signed-device pending |
| REQ-TEST-003 | Sustain full projection for at least 30 minutes | Pending hardware |
| REQ-DOC-001 | Maintain research, requirements, architecture, decisions and evidence | Foundation documentation |
| REQ-DOC-002 | Advertise only verified product behavior | Research-stage product documents |
| REQ-GIT-001 | Preserve meaningful commits, review/merge records and gate tags | Foundation history |

Non-goals: CAN/OBD, telemetry/HUD, Apple CarPlay, input injection, handlebar controls, audio routing, extra motorcycle models, production App Store release, and legacy iOS support.

Core implementation/host tests were introduced by `7a377f0e06dee79c989609bdd87e0c1df868bf11`; [Gate 1 host evidence](verification/GATE_1_HOST.md) records its fresh-checkout results and limitations. Later implementation must replace each Pending cell with implementation path, named test, verification record, and introducing/merge SHA. Hardware criteria may not be substituted with simulator success.
