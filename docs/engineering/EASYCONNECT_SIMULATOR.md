# App-side EasyConnect simulator pattern

## Mac-only display stress test

The dashboard loopback profile can exercise repeated Media 112 starts, heartbeat replies, paced Media 114 pulls, H.264 encoding and independent decode on a Mac. No motorcycle, iPhone, Wi-Fi pairing or real screen content is needed. From the repository root run

```sh
swift build --scratch-path build/SwiftPM --product EasyConnectProbe
swift build --scratch-path build/SwiftPM --product VideoInspector
python3 Tools/verify_easyconnect.py --minutes 1
```

Use `--minutes 30` for the longer run. The Mac probe generates a moving pattern through the display mailbox. The simulator checks the 800 × 400 output in batches of 88 frames, reissues starts, checks keyframes and compares decoded frames with completed writes. The default suite also tests two back-to-back starts before the first video pull. Neither run establishes iPhone thermal behavior, foreground navigation capture, radio reliability or 30-minute physical TFT operation.

Build both tools before running, especially after changing branches. The wrapper accepts only 1 or 30 minutes. With no arguments it runs the short protocol and fault suite. During long tests the simulator reports decoded batches to stderr about once per minute. The final receive gap includes time spent decoding batches on the Mac. It cannot measure display latency.

## Original simulator profile

Date: 2026-10-06. Gate 4 preparation only; Gate 3's finite capture acceptance remains separate. The owner confirms the motorcycle is a **2024 CFMoto 450NK**, previously reported in California. TFT firmware, pairing data and actual transport/identity compatibility remain unknown.

Independently reviewed source `05354e0` is integrated into the usual primary Xcode project with personal signing settings preserved; [review/integration evidence](verification/EASYCONNECT_SIMULATOR.md#final-review-and-integration). Install that updated app to access Dashboard Simulator. No repeated Gate 3 capture test is requested.

## Boundary

`EasyConnectTestSession` is an asynchronous app-side Network.framework adapter around the reviewed protocol core. It is deliberately a finite **synthetic-no-crypto simulator profile**, not production bike transport. It sends only generated RGB calibration bars, a moving marker and `HELLO 450NK`; it cannot take screen samples, use pairing credentials or start capture. The existing capture/TLS receiver mode remains unchanged.

Physical mode requires an explicit canonical private IPv4 address and Wi-Fi-scoped TCP. Callback peers must match that selected address. This is peer filtering, not cryptographic authentication. Traffic is not encrypted; only invented identity and generated pixels are permitted. There is no discovery, automatic joining, camera, QR persistence, hotspot entitlement, reconnect or background execution claim. The loopback exemption is explicit in host tests and available only in the iOS simulator UI, not the physical-phone UI. Do not point this profile at a motorcycle.

The three callback listeners (PXC, media control, media data) must all become ready before outbound wake. Up to four callback peers, unique selected channels, incremental bounded parsers and per-peer serialized writes are enforced. Existing handshake evidence gates DATA_START/NEXT. Capture negotiation is restricted to 800 x 384 at at most 30 requested FPS; actual pull rate is not inferred from that number. DATA_START forces real SPS/PPS/IDR, including a restart only after pending media writes drain. Media is produced only on pulls, with at most four media writes/1,048,580 bytes including in-flight ownership. Overflow is terminal, not a silent predictive-frame drop.

One session admits at most twelve frames and has a fixed thirty-second lifetime from listener preparation, including consent/wake/negotiation/write waiting. Completed means admitted writes drained with no buffered parser fragment, not independent decode or TFT display. Malformed exchange, peer EOF, send/encoder error, denied Local Network, occupied port, wrong interface or deadline end the session. Stop synchronously closes write admission and schedules serial teardown. The app excludes simultaneous capture/pattern starts, stops the synthetic session when backgrounded, and ignores stale UI callbacks using a generation. A new Start creates a new session; no automatic retry or capture restart.

## Host Verification

From the repository root, with the project's Python 3.12+ runtime:

```sh
swift test --scratch-path build/SwiftPM
python3 Tools/verify_easyconnect.py
```

The host executable runs the exact session source compiled into the app, with a loopback-only configuration. The independent Python dashboard parses the exchange and uses the existing separate VideoInspector process to decode twelve frames, check geometry/colors/moving marker, and verify startup/restart SPS/PPS/IDR order. Socket fault injection and held-completion tests exercise terminal behavior. Neither a host socket test nor an unsigned build validates physical Wi-Fi routing, Local Network consent, background lifetime or motorcycle identity.

## Optional Foreground Phone Check

After the reviewed increment is integrated and installed, build the Mac tools:

```sh
swift build --scratch-path build/SwiftPM
python3 Tools/DashSimulator/dash_simulator.py --bind <Mac-private-IPv4> \
  --phone <iPhone-private-IPv4> --video --inspector build/SwiftPM/debug/VideoInspector
```

Use a private trusted Wi-Fi network, with the Mac firewall allowing only the intended test. The default researched simulator ports are wake 10930, PXC 10922, control 10921 and data 10920. Start the simulator immediately before starting the phone session: its wake listener waits eight seconds. In the app's Dashboard Simulator section, enter the same Mac address and choose Start Pattern, keeping the app foreground. Local Network consent is separate from screen-capture consent; this test does not open the capture picker. The expected app result is Completed / twelve pattern frames, and the Mac must independently report PASS / twelve decoded frames. Report only sanitized outcome/count/error, never credentials or pairing QR contents.

The owner reports this finite check passed on 2026-10-06: Mac PASS / four channels / twelve decoded frames / keyframes 0 and 6 / pull-only; phone Completed / Synthetic identity / twelve pattern frames / two pattern keyframes. [Physical run and limitations](HARDWARE_INTEGRATION.md#ec-phone-001-synthetic-easyconnect-pattern-pass). No repeated happy-path or Gate 3 test is requested. This does not establish background, early Stop/manual restart, production identity or TFT compatibility.

The new profile is not the HELLO-on-TFT Gate 4 acceptance. That still requires a compatible stationary motorcycle, real pairing/topology details, an independently reviewed production identity/crypto implementation and verified restoration/Stop behavior. Locked/screen-off capture remains unsupported for the previously tested setup.

## Optional Lifecycle Checks

Use a fresh Mac simulator process for each case, starting it immediately before Start Pattern. The simulator is a finite twelve-frame success verifier, not an intentional-stop classifier: interruption before completion can print `SIMULATOR FAIL: invalid or incomplete synthetic exchange` and exit nonzero. That message alone does not prove either correct cleanup or an app defect; connection errors and timeouts use the same message.

1. Early Stop: start the pattern, then choose the pattern Stop control before Completed. Expect the phone's Session to settle at Stopped, Start Pattern to become enabled, counters to remain unchanged for ten seconds and no automatic retry. Retained counts are expected until a new Start.
2. Leaving the app: start another pattern and return Home before Completed. On returning, expect Session Stopped and the same terminal/counter/restart-admission behavior. This profile intentionally stops when backgrounded; it is not the existing full-display capture mode.
3. Manual Start: launch a fresh simulator process, then manually choose Start Pattern again. Expect a fresh per-session count and normal Mac PASS / twelve decoded frames / keyframes 0 and 6, with phone Completed / twelve pattern frames / two pattern keyframes. Another generic simulator failure is not a successful restart result and needs its phone Session/error fields clarified.

Report the final phone fields and counter stability for each case, plus sanitized Mac output. Do not send IP addresses, QR credentials, screen pixels or signing details. On 2026-10-06 the owner confirms both interrupted cases settle at Stopped, counters stay unchanged for ten seconds, no automatic retry occurs and Start Pattern is enabled again. Manual restart returns the original PASS with phone Completed / twelve frames / two keyframes. [Lifecycle report and clarification](HARDWARE_INTEGRATION.md#ec-phone-002-initial-stop-background-and-manual-start-report). The requested finite lifecycle checks are owner-reported complete; no repeat or reinstall is needed.

## Mac recovery verification

From the repository root on a Mac, run the recovery suite. The wrapper builds the inspector automatically.

```sh
python3 Tools/verify_recovery.py
```

The XCTest launches one loopback Python peer per scenario using the absolute
`RECOVERY_PYTHON` executable path. The peer uses four unique 127.0.0.1 ports
and independently inspects eight synthetic 800 × 400 frames per completed
attempt. Startup requires SPS/PPS/IDR. The scenarios cover recovery and Stop,
a second loss, disabled recovery, Stop during recovery, early disconnect and
video stall with PXC heartbeats, and a stalled second wake. The seventh case expects `.recoveryTimeout` within 19–25 seconds and eight decoded frames total. Resume and stall stop one second after the
first successful retry write, allowing all eight frames to be decoded. The
peer watches for unexpected additional wake attempts after closure.

This is a Mac-only synthetic transport and recovery check. It does not verify
physical Wi-Fi, motorcycle compatibility, capture or background behavior.

All seven cases passed on `d1230b1`. These host checks do not establish physical recovery.
