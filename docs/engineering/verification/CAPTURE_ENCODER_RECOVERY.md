# Bounded encoder recovery candidate

Date: 2026-10-05. Implementation candidate `c50933368aef885593344fb64c0706b92c031d65`, based on main `853f6d8`, branch `codex/capture-encoder-recovery`; final UI-test-only source checkpoint `06bb25e4c1b075dc7b1f8675163ffc5932f166f9`. Application, encoder and host test/tool sources are identical between these checkpoints. This is a candidate for physical testing, not a completed Gate 3 or proven background fix. See [owner report](../HARDWARE_INTEGRATION.md#cap-phone-007-invalid-encoder-session-and-peer-eof) and [phone procedure](../CAPTURE_RECEIVER.md#background-transition-diagnosis).

## Evidence Boundary

Owner reports phone framework error `-12903` and Mac STOPPED / media_header / peer_stopped after 110 decoded frames, elapsed 19.429 seconds. The installed iPhoneOS 27 SDK maps this status to `kVTInvalidSessionErr`. Authentication and some media decode succeeded in that run; the reason for native invalidity and exact failing operation are not established. Elapsed time includes connection wait, not FPS or transition latency. Owner subsequently confirms the failure occurred on returning Home, before opening Maps. Exact installed revision remains unconfirmed; the Home trigger does not prove why the session became invalid.

Apple's [compression-session lifecycle](https://developer.apple.com/documentation/videotoolbox/vtcompressionsession-api-collection) permits creating/configuring a session and requires retiring invalidated sessions. This does not promise that replacement will cure an iOS background failure. No documented guarantee or OS workaround is inferred.

## Candidate Policy

- One replacement budget belongs to the capture video session, not each new native encoder.
- Only invalid-session status from existing-encoder submission/callback/completion is eligible; startup/setup, extraction, unrelated and repeated failures remain terminal.
- Reserve/purge under the admission lock, discard the failed frame, retire the old encoder on the serial worker, and wait for the next fresh sample.
- Keep capture consent/resources, network connection, generation, geometry/format, timestamp admission, buffer bounds and existing deadlines unchanged.
- Require a fresh actual IDR with SPS/PPS, not merely a requested keyframe; predictive restart output fails closed.
- Stop cannot reopen admission. Construction after a reserved reset is checked before submission, and output is rechecked before queue admission. Old callbacks cannot populate replacement output.
- Queue purge cannot retract a packet already pulled into the one outstanding network send; complete packets remain ordered.
- UI exposes only reset count/operation; terminal errors use fixed operation/categories and numeric status, never arbitrary descriptions or phone pixels.

Internal worker-owned encoder protocol/factory supports fault-injection and construction/Stop tests; production uses the existing H264Encoder. Project/plist declarations are unchanged; no new dependency, capability, audio mode, recording or automatic capture/network restart is added.

## Verification

Focused worker/native tests PASS before the full run. Coverage includes one-use budget, repeated/initial/replacement failure, ineligible statuses, Stop before reset and during construction, unsent-chain purge, fresh-sample-only sequence/PTS, fixed format, rejected non-IDR restart, actual native invalidated-session submission and isolated retired callbacks. A real replacement access unit is inspected for SPS/PPS-before-IDR and decoded by the separate VideoInspector process at 800 x 384, using invented pixels only.

Coordinator bundled-Python `Tools/verify_capture_probe.py` exits 0 with executable source `c509333`: 38 portable and 62 distinct Swift tests (7 protocol adapter, 11 video, 21 core, 12 capture video, 11 capture state), 14 legacy socket cases, four Gate 2 decoded video cases, four decoder rejection cases, eight TLS/BGRA/NV12/authentication/fragment/idle cases, positive/seven-negative iOS SDK audit, unsigned simulator/iPhone build/analyze, four unavailable-only simulator UI tests and both built plists PASS. Documentation was edited separately during the run; executable source was unchanged. Existing AppIntents/debugger metadata warnings are not build/analyzer failures.

The initial UI assertions only proved accessibility existence; its counter screenshots overscrolled. The stricter `fa1f75c` check failed because LabeledContent child labels were visible but non-hittable. `f2d43d4` verified both counter viewports but failed restoring the virtualized offscreen picker. `770a2f0` passes all four UI tests after an explicit toward-top fallback. A final independent-review correction checks visibility after the tenth allowed drag without adding an eleventh. These intermediate failures are test-scrolling defects, not encoder/capture failures. Final exact-source `06bb25e` bundled-Python `Tools/verify_xcode.py` exits 0: unsigned simulator build/analyze and all four UI tests PASS. Exported portrait/landscape screenshots are inspected: both new labels/values are readable below the navigation bar without overlap, and toolbar Stop remains visible. The simulator reports capture unavailable and never encodes/transmits phone content; this is layout proof only.

Ramanujan independently approves implementation `c509333` with no actionable findings and passes 23 focused Swift tests using an isolated scratch directory, including the separate-process replacement decode. This is an independent implementation review/focused run, not a second full native suite. It also approves exact final source `06bb25e4c1b075dc7b1f8675163ffc5932f166f9` after the UI-only correction, with no remaining actionable findings; implementation approval is unchanged.

Ignored coordinator evidence is preserved in primary `build/CaptureEncoderRecovery/06bb25e/`: the full `cfmoto-encoder-recovery-verification.log`, focused/Swift logs, intermediate UI logs, `cfmoto-encoder-recovery-ui-final-verification.log`, `CaptureSDK/`, original `LaunchTests-20261005T054314109392Z.xcresult`, final `LaunchTests-20261005T055658930496Z.xcresult` and `RecoveryScreenshots-final/` with its attachment manifest. Portrait counter screenshot: `A44EDF31-03D5-425D-BFD1-6FDD0FFADE4F.png`; landscape: `BB03E1D2-A9DE-4A6D-A0FF-71F9A782202D.png`. No phone media, receiver code or personal signing values are included.

At the integration checkpoint below, no owner phone result for the candidate had been supplied. Subsequent owner evidence is recorded separately below; it does not establish general background reliability, lock support, visual-content acceptance, Gate 3 completion, hosted CI success or an additional push.

## Local Integration

Evidence commit `6f8ba82` merged into primary local main at `b53d04b0bebce92557788120a682189843ae93ad`, retaining the reviewed branch. Committed executable/project/test/tool files are byte-identical to approved `06bb25e`; no project/plist delta was merged or written. Structured signing preservation passes before/after merge and after verification: the primary project remains reviewed source plus exactly the owner's two original signing settings, the plist semantics match and committed files remain nonpersonal. The pre-existing untracked Xcode workspace is untouched.

Integrated primary repeats 38 portable/62 Swift tests and positive/seven-negative iOS SDK checks successfully; Mac receiver tools rebuild and repository/documentation validation passes. Logs: `build/CaptureEncoderRecovery/06bb25e/integrated-main-build.log`, `integrated-main-swift.log` and `integrated-main-sdk.log`. The full unsigned device/native suite belongs to the byte-identical branch implementation, and final simulator/UI checks to approved `06bb25e`, not a second full native run from personalized main. The next step is owner reinstallation and fresh-consent Home-first testing. This documentation checkpoint does not change executable source or constitute phone recovery evidence.

## Owner Follow-Up

On 2026-10-05, owner reports receiver PASS, 593 decoded frames at 800 x 384, and no failure when opening Google Maps; [CAP-PHONE-008](../HARDWARE_INTEGRATION.md#cap-phone-008-receiver-pass-with-google-maps-opened). Follow-up reports Encoder resets 1 / Reset operation submit and return to Idle after receiver completion. In the reviewed implementation these reset fields record a reserved invalid-session submission replacement; together with successful completion they support recovery-path use and completion-to-Idle in this finite cross-app run, not an independently observed visual-content test or general reliability guarantee. Exact reset timing/native cause is unconfirmed. The handoff targeted main `d843200` / approved source `06bb25e`; exact installed revision and this run's scope/consent remain unconfirmed. Sharing-indicator termination, measured counter stability, Maps panning/duration, live visual inspection and full lifecycle acceptance remain pending; Gate 3 stays open.
