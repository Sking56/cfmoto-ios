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

## Physical Evidence Follow-Up

On 2026-10-05 the owner reported receiver `PASS`, 227 decoded frames, width 800 and height 384 after the integrated phone-test checklist; [CAP-PHONE-005](../HARDWARE_INTEGRATION.md#cap-phone-005-lan-receiver-decode). The owner clarified "I just had the app open" and confirmed return to Idle after receiver completion; no Google Maps foreground/panning is claimed for this LAN run. This supports the first owner-reported physical phone-to-Mac decode success and completion-to-Idle, not an agent-observed run. Exact installed SHA/command, this run's format, selected capture scope, duration and prompts were not supplied. Do not infer FPS, sharing-indicator termination, stable post-stop counters or visual map fidelity from this result.

Actual Wi-Fi-only routing details, Local Network/capture prompts, Google Maps content/continuity, system/in-app Stop, lock, terminal counter stability and a new session through fresh consent still require run-specific evidence. Earlier owner-reported metadata/lock results apply only to the earlier metadata-only increment in [hardware records](../HARDWARE_INTEGRATION.md). Screen-off use stays unsupported for that observed setup; no Gate 3 tag is justified by this headless result alone.

## Local Integration

After the owner explicitly approved backing up/merging/restoring local signing files, `codex/capture-receiver` through evidence commit `3d4ca29c53821467e97651aa6db6327fc23aa9bc` was merged into `main` with merge commit `ad068e3d99c9947455f4f9a929f8bac9596493bb`. Committed application/project/package/test/tool files are byte-identical to reviewed source `7b1ab0c`; no executable changes were made during integration.

The original two local files have verified, private, Git-ignored backups in `build/LocalIntegration/capture-receiver-7b1ab0c/` (directory 0700, backup/prepared files 0600). A one-run local mechanical helper parses OpenStep project data through macOS `plutil` and the plist through `plistlib`. The owner's only semantic project differences were two existing signing settings; the original plist differed only in formatting. Source reference identifiers are mapped to reviewed identifiers, two new source references are added, and the existing Xcode formatting/comments are retained. Full structured equality checks prove the restored project matches reviewed semantics plus exactly the original two signing values; restored plist matches reviewed semantics with the new LAN usage description. Values and backups are not staged, committed, logged or pushed. The untracked Xcode workspace is untouched. Do not run the canonical project generator in the personalized primary checkout, because it overwrites local signing settings.

Full integrated primary-workspace verification PASS: bundled Python 3.12.14 `Tools/verify_capture_probe.py`, exit 0, against merge `ad068e3` with the restored local files. Repository checks, 35 portable tests, 52 distinct Swift tests, 14 legacy socket cases, four Gate 2 decoded video cases, eight TLS fixtures, iOS SDK audit, unsigned simulator/iPhone build/analyze, four unavailable-only UI tests and both built plists pass. The final structured preservation check also passes. This does not verify a signed physical install or actual phone capture/network delivery.

Ignored local integration evidence: `build/CaptureReceiverVerification/7b1ab0c/integration/main-ad068e3.log` and `build/LaunchTests-20261005T045007105972Z.xcresult`. No further push, Gate 3 tag, hosted CI claim or compatibility claim is made.

## Background Diagnostic Follow-Up

Date: 2026-10-05. Source `7e734971bbfab5af5d03d05aa62cd9d659896154`, based on `985e3ca`; [owner failure record](../HARDWARE_INTEGRATION.md#cap-phone-006-immediate-encoder-stop-when-leaving-app). Full Display and entire-screen consent were owner-confirmed, followed by immediate receiver STOPPED on leaving the app and the phone's generic encoder-stop message. The generic catch identifies the failure path, not its native cause. Foreground PASS / completion-to-Idle evidence remains separate.

This increment changes diagnostics only: a fixed encoder-error allowlist with numeric framework statuses; distinct dropped-frame versus missing-output classification; fixed receiver stages/reasons plus validated decoded counts and elapsed time. Successful receiver output, wire format, consent, network deadlines, buffer limits and terminal encoder policy are unchanged. No automatic restart, audio, unbounded retry or background-task workaround is added. Project/plist source files are unchanged, so integration does not require rewriting personal signing files.

Regressions cover all phone error categories and arbitrary-error privacy, terminal cleanup after invalid frame, callback framework/drop/missing-sample distinctions with permanently closed failed encoders, safe Mac failure output/cleanup and unchanged PASS output. Coordinator bundled-Python `Tools/verify_capture_probe.py` exits 0 with executable code identical to `7e73497`: 38 portable tests, 55 distinct Swift tests, 14 legacy sockets, four Gate 2 decoded cases, eight TLS fixtures, positive/seven-negative iOS SDK audit, unsigned simulator/iPhone build/analyze, four unavailable-only UI tests and both built plists PASS. Evidence documentation was edited separately during verification; executable source was unchanged. The existing benign AppIntents metadata warning remains. A first sandboxed standalone Swift test could not write the global module cache; the approved full verifier subsequently passes.

Ramanujan independently approves exact `7e734971bbfab5af5d03d05aa62cd9d659896154` against `985e3ca` with no actionable findings, confirming terminal policy, privacy allowlists and absence of retry/background workarounds. Its isolated verification passes seven focused Python and 16 focused Swift tests, not an independent repeat of the full native verifier. Ignored coordinator artifacts are preserved in primary `build/CaptureBackgroundDiagnostics/7e73497/`: `exact-source-check.log`, `CaptureSDK/` and `LaunchTests-20261005T051721575962Z.xcresult`. This diagnostic revision has not been physically tested and no background fix, Gate 3 tag or further push is claimed.

Apple's [iOS capture sample](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-on-ios) was re-read on 2026-10-05: full-display capture uses `screen-capture` for background stream survival; its separate audio path serves microphone samples. This does not prove this custom VideoToolbox/transport path. The installed iPhoneOS 27 SDK confirms error constants are available, but no numeric error was supplied for the failed phone run.

Integration: branch evidence commit `03b0130` merged into local main at `29df6dbf80d8cb9e708ad65b9cd519635a70d6ae`. Committed executable/project/test/tool files remain byte-identical to approved `7e73497`. No project/plist changes were merged or written; the original local signing preservation check passes before and after integration, and the untracked workspace is untouched. Integrated main repeats 38 portable/55 Swift tests and positive/seven-negative iOS SDK checks successfully; repository/documentation validation passes. Swift output is preserved as ignored `build/CaptureBackgroundDiagnostics/7e73497/integrated-main-swift.log`. The full unsigned build/analyze/UI run above belongs to the branch executable source, not a second native build from personalized main. No phone diagnostic rerun or additional upload has occurred.

Subsequent owner evidence identifies numeric invalid-session status `-12903` with 110 decodes before peer EOF; [CAP-PHONE-007](../HARDWARE_INTEGRATION.md#cap-phone-007-invalid-encoder-session-and-peer-eof). The no-numeric-error/no-rerun statements above describe the earlier checkpoint only. Owner confirms this run failed on returning Home before opening Maps; exact installed source remains unconfirmed. The next local increment is a bounded encoder replacement candidate, with separate [recovery evidence](CAPTURE_ENCODER_RECOVERY.md); successful physical background recovery is not established.
