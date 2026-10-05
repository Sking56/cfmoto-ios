# Capture feasibility probe

Historical metadata-only increment at `73b4857`. The subsequent opt-in encoded LAN test is documented separately in [Capture receiver](CAPTURE_RECEIVER.md); the default metadata boundary below remains applicable in that mode.

Gate 3 preparation, not completion. The development branch adds system capture selection, local metadata counters and Stop. It does not encode, transmit, preview or save screen contents. There is no receiver/450NK connection. The owner reports installation success and increasing 800 x 384 / `34323066` / 2-plane metadata; [initial phone record](HARDWARE_INTEGRATION.md#cap-phone-001-initial-metadata). Installed signed values, exact consent/scope, Stop and background behavior remain unverified. No `mvp-gate-3` tag is justified by compilation, the unavailable-only simulator or this initial metadata report.

## Code Boundary

`OpenCFMoto/Capture/ScreenCaptureProbe.swift` uses iOS 27 ScreenCaptureKit only where importable. The installed iPhoneOS SDK supplies it, while the iPhoneSimulator SDK does not. The fallback disables Start, reports unavailability and keeps zero/unobserved metadata; it never manufactures frames. The real-device branch is separately type-checked and compiled/analyzed for unsigned `generic/platform=iOS`.

The picker is observed before presentation. Full Display uses `present()`; Current App uses `presentForCurrentApplication()` as a negative control. This labels the requested entry point, not independently proven scope/content of a returned filter. There is one owned stream/output and one serial sample queue. The test configuration requests 800x384, no audio; actual buffer dimensions/format/orientation come from delivered complete frames. No unavailable macOS pixel-format/queue-depth/FPS/update settings are used. Microphone/camera controls are hidden; no corresponding usage keys, outputs or recordings exist.

`CaptureState.swift` prevents overlapping starts/stale selection callbacks. Stop invalidates authorization before closing metadata admission. A pending SDK start must finish before its stream is stopped; uncertain resources remain retained and new starts blocked. SDK failures show code only, not raw error text. A best-effort 15-second main-run-loop timeout blocks restart without pretending resources stopped. Deadline tokens reject an already-queued timeout for a completed/replacement operation. Actual timing/background/callback ordering still need physical evidence.

`CaptureMetrics.swift` owns one locked snapshot, no pixels/samples and no per-frame actor tasks. Valid complete metadata with increasing finite PTS updates it; incomplete/invalid events have counters. A constant-space terminal-generation high-water mark makes closure irreversible even if stop precedes begin. Old output/delegate callbacks cannot close a newer generation. Reset clears prior metadata before fresh consent. UI reads once per foreground second; counters are not a throughput benchmark.

Info.plist has `NSScreenCaptureUsageDescription` and exactly `UIBackgroundModes = [screen-capture]`. Both built plists are checked. Unsigned compilation does not establish installed signing/capability behavior or the prompt. No network usage key is added because the probe opens no sockets.

## Verification

```sh
python Tools/verify_capture_probe.py
```

Requires Python 3.10+, Xcode 27/iOS SDK/runtime on the recorded Mac. Checks portable tests, positive SDK declarations/probe code, seven individually rejected macOS-only members, lifecycle/metadata tests, existing Gate 2 regressions, simulator UI, unsigned iPhone build/analyzer and both built plists. Simulator tests explicitly check unavailability, disabled Start, zero/unobserved metadata, source choice without capture and portrait/landscape controls. Attachments contain simulator probe UI only, not real screen streams. See the [exact-revision verification record](verification/CAPTURE_PROBE.md) for coordinator and independent dispositions.

## Physical Consent Run

Use a parked/stationary setup. No MotoPlay QR/bike network is needed. Open the generated project, connect/unlock the iPhone, choose the owner's development team and unique bundle identifiers, then build/run on the phone. Do not commit signing credentials. Record commit, model/OS build, Xcode/SDK and installed bundle/capability values.

Plan for an unlocked phone with the screen on. Apple's [iOS sample](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-on-ios) documents full-display capture while the capture app is backgrounded; that is not a guarantee of live navigation content with the phone locked/display off. This approach captures displayed content, not an independent Maps/Waze renderer. Reduced brightness is different from locking. The owner reports apparent capture interruption on lock and return to Idle in [CAP-PHONE-003](HARDWARE_INTEGRATION.md#cap-phone-003-apparent-lock-interruption), then successful manual restart with an intentional per-session counter reset in [CAP-PHONE-004](HARDWARE_INTEGRATION.md#cap-phone-004-manual-restart-and-counter-reset). Treat screen-off use as unsupported for this setup. Exact SDK callbacks/error/consent flow remain unverified, and counters alone cannot prove map pixels remain available.

1. Confirm idle/zero metadata before Start. Choose Full Display, cancel the system picker, require idle/no frames. Late cancelled results must not start capture.
2. Start again and deliberately approve full-display sharing. Record prompt/scope locally and check changing complete counters plus real dimensions/format/orientation. Do not commit recordings/destinations.
3. Stop in-app and require frozen counters. Start again only through fresh selection. Repeat with the system stop-sharing control; no automatic restart. Record codes/callback ordering without screen content.
4. Test Current App as a negative control, then switch apps. Separately repeat Full Display with Apple Maps/Waze foreground for two minutes. Counters on returning are not receiver decode/content-fidelity proof. Lock/rotation/relaunch are separate observations.
5. If blocked/timed out, stop sharing through the system and restart the app; do not infer the retained stream stopped. Report code/phase. Do not proceed to driving or claim sustained projection.

Owner follow-up [CAP-PHONE-002](HARDWARE_INTEGRATION.md#cap-phone-002-panning-and-system-stop) reports 4374 frames after about one minute of panning and Idle after system stop-sharing. It does not supply a starting count/exact duration, so it is not an FPS measurement. For a separate lock test, start fresh Full Display consent, note count, open navigation, lock 30 seconds, then unlock/return and record phase/count/code. Stop any remaining sharing through the system. Live receiver inspection is still needed to distinguish navigation content from lock/blank frames.

Next integration needs actual buffer metadata, bounded asynchronous encoder/transport ownership, the two deferred Gate 2 media-test gaps and independent receiver decode. Background navigation/endurance/thermal/network/450NK acceptance remain later evidence.
