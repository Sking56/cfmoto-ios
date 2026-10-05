# Capture probe verification

Date: 2026-10-04. Exact source candidate: `73b485756d2eb202f6a3e64c555a07f7acbe337a` on local `codex/capture-feasibility`, based on published Gate 2 checkpoint `817e8e7`. This verifies a consent/metadata-only feasibility probe, not Gate 3 capture-to-receiver completion. See the [boundary and physical checklist](../CAPTURE_PROBE.md).

Environment: macOS 27.0.1 (26A434), Xcode 27.0 (27A266a), Swift 6.4, iPhoneOS/iPhoneSimulator SDK 27.0 and bundled Python 3.12.14. Simulator destination: arm64 iPhone Air, iOS 27.0 (24A434), `F0885868-B8B2-4FE9-BCC5-DE535995734C`. The owner reports iPhone 17 Pro/iOS 27.0.1; that phone has not been tested.

## Coordinator Checks

Detached checkout `.worktrees/capture-coordinator` was clean before/after verification and deterministic project regeneration. The primary checkout's pre-existing untracked Xcode workspace was not included or changed. Loopback, VideoToolbox, CoreSimulator and Xcode result-cache access required sandbox escalation. No phone, bike or external receiver was contacted.

`python Tools/verify_capture_probe.py` exited 0 at the exact source candidate:

| Check | Result |
|---|---|
| Portable repository/reference/scheme/documentation validation | PASS |
| Python unit tests | PASS: 29 |
| Swift host tests | PASS: 44 (21 core, 5 adapter, 7 video, 11 capture state/metadata/deadline) |
| Actual iOS SDK/probe type-check | PASS: arm64/iOS 27, Swift 6 |
| Individually unavailable macOS members | PASS: all seven produce explicit iOS-unavailability diagnostics |
| Gate 2 regressions | PASS: 14 legacy socket cases, two twelve-frame independently decoded synthetic-video cases, four decoder rejection cases |
| Native simulator build/analyze/UI | PASS: three UI tests; zero failures, skips or expected failures; structured runtime warnings empty |
| Unsigned generic iPhone build/analyze | PASS; no signing/install claim |
| Both built Info.plists | PASS: capture usage explanation, exactly `screen-capture` background mode, no microphone/camera usage keys |
| Project regeneration / `plutil -lint` / final porcelain status | PASS: deterministic project, valid plist and clean checkout |

The iPhoneSimulator SDK lacks ScreenCaptureKit. Simulator UI explicitly requires unavailable status, disabled Start/Stop, zero/unobserved metadata, non-starting source selection and accessible portrait/landscape controls. The real ScreenCaptureKit branch is separately type-checked and compiled/analyzed with the iPhoneOS SDK. Neither establishes real consent/sample delivery.

Ignored final artifacts are preserved in the primary checkout: `build/capture-final.log`, `build/capture-final-summary.json`, `build/LaunchTests-20261004T234814147640Z.xcresult` and `build/CaptureFinalAttachments`. Structured result inspection reports three passing tests and no runtime warnings. Both attachments were visually inspected: controls/text fit, disabled controls are muted, and the landscape image fills its frame. EXIF-aware inspection gives portrait 1260x2736 and landscape 2736x1260 with nonblack bounds covering each entire image. These are simulator UI screenshots, not captured screen streams.

An earlier exact-candidate run at `29d4d9527ac1a96648e04b0c551a3c2d407b807c` passed tests, but its landscape attachment was taken during rotation and contained a blank region. That attachment is not landscape-layout evidence. The final test waits for landscape app bounds and captures the full screen; final source also imports Combine explicitly and mutes disabled controls. Earlier results are not relabeled as final-source results. Final logs retain only the nonblocking AppIntents metadata-skip warning; the implicit Combine warning is gone.

## Independent Review

The user authorized reviewer Descartes (`01a10934-9b2f-7d51-bf88-84ef49ce7eda`), who did not author the implementation. Initial static review found two P2 issues, both corrected before the first committed candidate:

- A terminal output callback could arrive before queued start completion and reopen metadata admission. A locked terminal-generation high-water mark now makes closure irreversible, with deterministic end-before-begin/stale-generation tests; the actor rejects activation after closure.
- Simulator assertions did not establish unavailable-only behavior. Tests now explicitly check disabled Start, unavailable status and zero/unobserved metadata before/after source choice.

Final independent disposition: APPROVE exact source `73b485756d2eb202f6a3e64c555a07f7acbe337a` for consent/metadata-only preparation; no actionable blockers. Descartes reviewed the final delta and separately ran the full verifier in detached `.worktrees/capture-independent`. It exited 0: 29 Python, 44 Swift and three UI tests, all SDK/Gate 2 regressions, unsigned simulator/iPhone build/analyze and both built plists PASS. Structured UI result has zero failures/skips/expected failures and empty runtime warnings. Project regeneration, plist lint and final clean checkout passed. Reviewer inspected the saved portrait/landscape attachments: visually clean with full nonblack bounds, no rotation crop. Combine warnings are resolved; only nonblocking AppIntents metadata-skip warnings remain.

Independent final artifacts are preserved in primary `build/`: `independent-capture-probe-73b4857.log`, `independent-evidence-check-73b4857.json`, `independent-xcresult-summary-73b4857.json`, `independent-attachment-check-73b4857.json`, `LaunchTests-20261004T235640533825Z.xcresult` and `independent-attachments-73b4857`. Earlier approval/runtime results remain distinct in `independent-capture-probe-29d4d95.log`, `independent-evidence-check-29d4d95.json` and `LaunchTests-20261004T233738310417Z.xcresult`; they are not substituted for final-source checks. Reviewer is closed after preserving evidence; temporary verification checkouts are removed after copying ignored artifacts.

## Integration

Evidence/handoff checkpoint `37df19e` changes documentation only and passes portable validation, 29 Python tests and diff checks. It was merged without conflicts into local main at `94debcb90e2f7914f3782da5136cfe6176eba800`, retaining the workstream branch. A follow-up documentation-only checkpoint records that merge; the source/project/tools/CI/tests are unchanged from reviewed `73b4857`. Published origin/main and Gate 1/2 refs remain at their confirmed upload revisions. New capture work has not been pushed. No Gate 3 milestone is created.

## Limits And Next Step

No screen samples/pixels are retained, encoded, previewed, saved or transmitted by this probe. Complete/incomplete/invalid counts and buffer dimensions/format/planes/orientation are bounded metadata only. Pending starts/uncertain resources prevent overlapping restart; a 15-second main-run-loop timer is best-effort, not proven background/wall-clock enforcement. Actual picker scope, observer/filter lifetime, terminal callback ordering, revocation and audio exclusion require physical observation.

NOT RUN: owner-signed installation/capabilities, actual consent/cancellation, samples, system Stop, background navigation, rotation/lock/interruption, capture-to-independent-receiver, network/identity/RSA/TFT behavior or endurance. The two deferred Gate 2 media coverage gaps still precede asynchronous encoder/transport integration. No `mvp-gate-3` tag, alpha release, capture-branch push or hosted CI success is claimed.

Next: owner-signed, stationary iPhone consent/metadata run using the checklist. No MotoPlay QR or bike network is needed. Store sanitized counters/codes and exact build identifiers only, not screen recordings or destinations.
