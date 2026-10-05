# Capture receiver preparation evidence

Date: 2026-10-04 (owner's local date). This is a development increment, not a completed Gate 3, bike transport, mirroring release or physical-device acceptance. Source candidate: `7b1ab0caaf7b86819289f81d30b8abbef3fe99f4`, based on `2baac3f72d8b5c4f9f2424cf6978bbf787f691c9`, retained on `codex/capture-receiver`. Documentation evidence follows the source commit and does not change its executable code.

## Scope

Opt-in LAN mode after fresh system capture consent, default metadata-only mode, direct BGRA/observed `420f` encoding, one retained source buffer, bounded encoded queue, outbound private IPv4 Wi-Fi TLS with exact ephemeral certificate pin and random one-run token. The separate finite Mac receiver independently parses/decodes in memory and emits counts/dimensions only. No phone content, recording, credentials or signing identifiers are evidence artifacts. See [boundary and phone checklist](../CAPTURE_RECEIVER.md).

Native preview is deliberately deferred. Headless decode counts cannot establish Google Maps content, orientation, map fidelity, FPS or uninterrupted background delivery. EasyConnect production identity, association/routing, TFT projection and reconnect remain out of scope for this increment.

## Review Corrections

Darwin's independent read-only implementation review found two actionable P2 issues, both fixed before this candidate:

- An admitted buffer could be queued after Stop teardown/settlement. Admission now holds its lock through worker enqueue; a held-worker/concurrent-Stop regression exercises the ordering. Stop remains terminal and new capture cannot start while the retired worker is owned.
- Ordinary stdout exposed the token-bearing receiver code to redirected logs. CLI now requires explicit `--show-code` and writes only to an isatty-verified controlling terminal, failing closed without it. A portable regression checks that no stdout/stderr fallback exposes the code. The owner must still use an unrecorded terminal and keep the code private.

Darwin approves exact source `7b1ab0caaf7b86819289f81d30b8abbef3fe99f4` against `2baac3f`: no actionable full-diff findings. Both P2 fixes, rational throttling and persistent Stop are confirmed. Independent native verification below was run separately, not inferred from coordinator results.

## Coordinator Checks

Fresh detached checkout: `.worktrees/capture-receiver-verify`; clean before/after; exact hash above. macOS 27.0.1, Xcode 27.0 (27A266a), Swift 6.4, iPhoneOS/iPhoneSimulator 27.0 SDKs; iPhone Air simulator `F0885868-B8B2-4FE9-BCC5-DE535995734C`. Built-in system frameworks only; no external crypto/video dependency introduced.

Command: bundled Python 3.12.14 `Tools/verify_capture_probe.py`, exit 0. This runs the following sequential checks:

| Check | Result / boundary |
|---|---|
| Repository references, scheme and documentation links | PASS; includes Xcode-comment/nested-TargetAttributes regression and LAN permission/discovery checks |
| Portable tests | 35 PASS |
| Swift tests | 52 distinct tests PASS; repeated by regression scripts, not counted twice |
| Legacy protocol sockets | 14 existing cases PASS |
| Gate 2 synthetic video | Four cases PASS: 12 decoded moving synthetic frames each, one-byte/full reads, individual/batched pulls, startup/restart SPS then PPS before first IDR; held send completion/late teardown unit coverage |
| Independent decoder negative cases | Four existing malformed/truncated/startup cases rejected |
| Actual host TLS capture fixtures | Eight PASS: BGRA, changing two-plane full-range NV12, fragmented commands (12 decoded frames per positive case), wrong pin, wrong token, bad ready, unknown command, idle deadline |
| Ownership / source validation | Held worker admits one frame; concurrent Stop cannot overtake enqueue; pre-begin/duplicate Stop stays terminal; invalid/regressing PTS rejected; rational CMTime throttle; unsupported formats rejected |
| iOS SDK audit | Positive declarations compile; seven macOS-only members explicitly rejected for iOS |
| Simulator | Unsigned build/analyze and four unavailable-only UI tests PASS; zero frames, Start disabled; LAN choice alone does not start/network |
| iPhone target | Unsigned `generic/platform=iOS` build/analyze PASS; actual ScreenCaptureKit branch compiled, not executed |
| Built plists | Both platforms retain screen-capture-only background mode, capture/LAN descriptions, no microphone/camera permission or Bonjour discovery |
| UI inspection | Metadata and LAN portrait/landscape screenshots checked; native Form text fits; persistent toolbar Stop is visible; no phone pixels/code in screenshots |

Native output has the existing benign AppIntents metadata-skipped warning; no compilation/analyzer failure. Ignored coordinator artifacts preserved under `build/CaptureReceiverVerification/7b1ab0c/coordinator/`: complete `exact-source-check.log`, `CaptureSDK/`, `ReviewScreenshots/`, unsigned built `DeviceInfo.plist`/`SimulatorInfo.plist`, and `LaunchTests-20261005T042043668479Z.xcresult`. These artifact paths are local, not portable evidence links or committed build products.

## Independent Checks

Darwin created a separate clean detached `.worktrees/capture-receiver-review` at the exact source hash and ran the same bundled-Python `Tools/verify_capture_probe.py`, exit 0. All coordinator rows above independently PASS: 35 portable, 52 distinct Swift, 14 legacy sockets, four Gate 2 decoded video cases, eight TLS cases, SDK positive/negative checks, four unavailable-only UI tests, unsigned simulator/iPhone build/analyze and both built plists. All four metadata/LAN portrait/landscape screenshots were independently inspected: correct orientation, visible Stop, no overlap or exposed credentials; structured runtime warnings are empty. Tracked source remains clean. No actual phone screen was captured or transmitted.

Ignored independent artifacts preserved under `build/CaptureReceiverVerification/7b1ab0c/reviewer/`: `independent-capture-receiver-7b1ab0c.log`, `independent-command-report-7b1ab0c.json`, `independent-artifact-check-7b1ab0c.json`, `independent-attachments-7b1ab0c/` (including oriented screenshots), `CaptureSDK/`, built `DeviceInfo.plist`/`SimulatorInfo.plist` and `LaunchTests-20261005T042528510473Z.xcresult`. Temporary verification checkouts may be removed after preserving these artifacts; the implementation branch/worktree is retained for integration.

## Pending Physical Evidence

This revision has not been owner-signed/installed or run on a phone. Actual Wi-Fi-only routing, Local Network/capture prompts, phone `420f` encode/decode, Google Maps content/continuity, system/in-app Stop, lock, terminal counter stability and a new session through fresh consent remain pending. Earlier owner-reported metadata results apply only to the earlier metadata-only increment in [hardware records](../HARDWARE_INTEGRATION.md). Screen-off use stays unsupported for that observed setup.

Primary `main` remains at `2baac3f` with owner-local project/Info.plist formatting/signing edits and untracked Xcode workspace untouched. Integration is awaiting the owner's signing-preservation choice. No further push, Gate 3 tag, hosted CI claim or compatibility claim is made.
