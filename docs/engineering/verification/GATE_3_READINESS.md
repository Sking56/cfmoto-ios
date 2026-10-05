# Gate 3 finite capture readiness

Date: 2026-10-05. Owner-reported finite phone functional checklist complete; final readiness audit/checkpoint remains separate. Primary handoff `2dedc00f297707c4f95575648989e1302d44cd07`; unchanged executable source is reviewed aggregate `016a3c3116f28cb91028abebf2670cffb37de864`, including reviewed phone source `7b404a7175d62d6492c13fc73a7cece833b297e7`. Documentation follows those source revisions; no installed-binary SHA attestation is claimed.

## Scope

The MVP Gate 3 path is real ScreenCaptureKit -> video pipeline -> Mac simulator/receiver, with Waze able to become foreground. This is the explicit finite private-Wi-Fi TLS capture probe, not EasyConnect production identity/transport or a bike connection. It decodes/optionally displays in memory, without recording. Thirty-minute projection, physical TFT test pattern/mirroring, cellular coexistence and production recovery/release remain later acceptance work. The example thirty-minute verification entry in the MVP is not evidence that such a run occurred here. Lock/screen-off use stays unsupported for the recorded setup.

## Physical Evidence

Owner-reported environment is iPhone 17 Pro / iOS 27.0.1. No agent operated the phone or inspected real pixels during these latest tests. Keep each case separate:

| Check | Evidence | Disposition |
| --- | --- | --- |
| Full Display navigation capture | [CAP-PHONE-008](../HARDWARE_INTEGRATION.md#cap-phone-008-receiver-pass-with-google-maps-opened) and subsequent map previews | Reported cross-app delivery with Google Maps |
| Corrected orientation | [CAP-PHONE-012](../HARDWARE_INTEGRATION.md#cap-phone-012-correct-orientation-with-unchanged-source-content-dimensions) | Owner reports correct orientation in finite PASS |
| Larger source/readability | [CAP-PHONE-013](../HARDWARE_INTEGRATION.md#cap-phone-013-legible-larger-source-with-receiver-timeout) | Actual reported 800 x 1600 source, 1600 x 736 upright crop, fit 0.5, sharper/legible; this run ended timeout |
| Clean finite completion | [CAP-PHONE-014](../HARDWARE_INTEGRATION.md#cap-phone-014-clean-receiver-completion-after-duration-correction) | 672 decoded / 800 x 384 PASS, Idle/Stopped, normal finish text/no other errors |
| In-app and system early stops | [CAP-PHONE-015](../HARDWARE_INTEGRATION.md#cap-phone-015-early-stops-and-manual-restart-behave-as-expected) | STOPPED expected; both phone Idle/Stopped, indicator gone, unchanged counters for ten seconds |
| Manual restart | CAP-PHONE-015 | Reset per-session counters and finite PASS |
| Waze foreground | [CAP-PHONE-016](../HARDWARE_INTEGRATION.md#cap-phone-016-waze-pass-and-separate-picker-cancellation-confirmation) | 761 decoded / 800 x 384 PASS, Idle/Stopped/error none, readable/upright/moving preview |
| Pre-sharing picker cancellation | CAP-PHONE-016 clarification | Separately owner-confirmed expected cancellation behavior; the 937-frame case was active sharing then Stop, not cancellation |

Counts/geometry/reset fields are not copied between runs. The owner explicitly confirms the receiver ran from primary `/Users/sjc/Documents/Projects/cfmoto-ios` and the last post-quality-update phone install used that folder's Xcode project. Controlled handoffs and byte identity tie this execution/build-path provenance to approved aggregate `016a3c3` and unchanged phone source `7b404a7`; it is not independent installed-binary SHA attestation. Latest Layout revision and per-direction/color/crop measurements were not separately supplied. No measured FPS, sustained performance, general background or bike compatibility guarantee follows from these reports.

## Source And Verification

Independent approvals and exact artifact provenance are in [receiver](CAPTURE_RECEIVER.md), [encoder recovery](CAPTURE_ENCODER_RECOVERY.md), [preview](CAPTURE_LIVE_PREVIEW.md), [orientation](CAPTURE_ORIENTATION.md), [attachment reading](CAPTURE_LAYOUT_ATTACHMENTS.md), [quarter-turn correction](CAPTURE_LANDSCAPE_HANDEDNESS.md), [source resolution](CAPTURE_SOURCE_RESOLUTION.md) and [receiver duration](CAPTURE_RECEIVER_DURATION.md).

The reviewed aggregate has 53 portable Python/90 Swift/ten synthetic TLS cases PASS in integrated primary. Native positive/seven-negative SDK audit, unsigned simulator/iPhone build/analyze, four unavailable-only simulator UI tests, built plists and legacy/video socket fixtures belong to the recorded byte-identical native component revisions, not an unperformed fresh full native run on this documentation checkpoint. Simulator UI cannot prove capture. Current focused host verification passes all eleven CaptureStateTests without source edits, including cancel/reset/stale callbacks; log `/private/tmp/cfmoto-cancel-state-confirmation.log`.

## Closeout Boundary

Ramanujan's independent read-only readiness audit accepts the Waze, separate cancellation, early-stop stability and manual-restart reports without requesting repetition. The initial audit finds two P2 closeout issues: unconfirmed physical source provenance and obsolete receiver-guide geometry. The guide is corrected to LAN 800 x 1600 request / bounded stable actual source / fixed 800 x 384 output. Subsequent owner confirmation supplies primary execution/build-path provenance as described above. The reviewer explicitly accepts that confirmation with controlled history and unchanged approved source, disposing of both issues for bounded finite Gate 3 functional acceptance. No installed SHA is inferred from counts or a feature fingerprint. Final exact-document verification/review follows this documentation-only disposition commit before checkpoint closeout.

Clean public checkpoint `a0b7397aa09c5977dd69823f55a586d96cf0bb39` passes repository/link/Xcode-reference validation and all 53 portable Python tests, with a clean tracked worktree and byte-identical executable/package/test/tool/public-project source to approved `016a3c3`. Ignored primary artifacts are `build/CaptureGate3Readiness/a0b7397/`: focused capture-state log and clean-public repository/Python logs. This provenance follow-up is documentation-only; final exact-document verification follows its commit. Existing source verification remains linked to unchanged revisions without another full native sweep. The audit confirms Waze foreground is the Gate 3 requirement and the example thirty-minute record is not a mandate for this finite scope. No edits, actual capture, personal-settings inspection, push or tag are performed by the reviewer.

The completed owner-reported phone functional cases need no repeat absent a regression. Any formal Gate 3 checkpoint must identify its verified source and verification disposition, retain installed-revision uncertainty where applicable, and obtain authorization for a new tag/upload rather than infer it from a PASS. No new Gate 3 tag, push, hosted CI claim or release is made here. Bike QR/model/firmware/market identity is still needed before physical TFT work; that does not invalidate this finite Mac capture evidence.

## Final Acceptance

Ramanujan independently approves exact documentation checkpoint `5dd63d5c066a671af64a2f9fc3ee4af252d4b1ae` for bounded finite Gate 3 capture acceptance, with no remaining actionable issues. The reviewer passes repository/link validation and `git diff --check`, confirms the public worktree is clean, and accepts the four-document disposition of both initial P2 findings. The coordinator independently passes the same clean-checkout checks and confirms executable/package/test/tool/public-project byte identity with approved `016a3c3`; ignored repository log is `build/CaptureGate3Readiness/5dd63d5/cfmoto-gate3-readiness-5dd63d5-repository.log`. Primary signing preservation passes with only the original personal project/plist/workspace changes left unstaged.

This final acceptance record is documentation-only and follows the approved checkpoint; it does not represent another native/phone test or installed-binary attestation. Finite Gate 3 acceptance is complete for the scope above. A milestone tag/upload remains separately authorized work, and Gate 4 physical TFT integration plus later endurance/release acceptance are not completed.
