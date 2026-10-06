# App-side synthetic EasyConnect verification

Date: 2026-10-06. Base `5c3df6fe43824bee85a482564b6b784ea4efb7d9`, branch `codex/easyconnect-simulator`. Gate 4 preparation, not TFT acceptance. [Boundary and optional foreground test](../EASYCONNECT_SIMULATOR.md). Owner confirms 2024 CFMoto 450NK; firmware/pairing/topology are still unknown.

## Implementation

New asynchronous app-side session reuses the existing wire parser, negotiation evidence, bounded write queue and real H.264 encoder. It prepares callback listeners before wake, scopes physical operations to Wi-Fi, filters an explicitly chosen simulator IPv4 peer, advertises invented identity and produces only requested generated `HELLO 450NK` frames. Twelve admitted frames/one thirty-second attempt, no silent queue dropping/reconnect/capture integration/production crypto/association/discovery. Send drain is not independent decode; real phone routing/permission and TFT behavior are not claimed.

Initial independent review finds two P2 ownership gaps: early UI release after pattern Stop, and using capture.canStop rather than capture resource settlement for mutual exclusion. Both are corrected: pattern owns its worker until the cleanup terminal callback; late active UI updates are ignored while stopping. Pattern Start checks capture.resourcesSettled, an availability-independent read-only expression equivalent to the existing capture start resource guard. Capture.canStart behavior is unchanged. A held-worker regression covers Stop/restart admission; existing capture state tests remain intact. Final exact-source signoff is pending.

## Coordinator Checks

Baseline: 53 portable Python/90 Swift tests PASS before edits. Current complete Swift suite: 102 distinct tests PASS, including eleven transport/model tests and a generated-label encode/independent-decode check. All 53 portable Python tests PASS. The initial label test fails because its Quartz text transform places inverted text outside the expected band; that failure is preserved separately. Corrected decoded bitmap is inspected upright/legible at 800 x 384, with calibration colors and moving marker retained. No real screen pixels or owner images are stored.

The independent Python simulator socket harness passes nineteen scenarios: five twelve-frame actual independent-decode cases (one-byte/coalesced framing, serial/batched pulls and delayed wake), twelve injected protocol/connection/deadline cases, pending-wake explicit Stop and occupied callback port. Startup and restart require ordered real SPS/PPS/IDR; decode checks geometry, calibration colors and marker movement. Stalled wake expires at the unchanged thirty-second session deadline. Model-only ownership changes follow that run; final executable regression verification remains pending.

Unsigned simulator build/analyze and generic iPhone build/analyze PASS. Updated simulator UI tests, existing legacy socket/video checks, final synthetic TLS regression and exact-source independent signoff remain in progress at this initial source checkpoint. Simulator UI/unsigned builds are not physical capture, consent, routing, installation or TFT proof.

Logs remain ignored/private: `/private/tmp/cfmoto-easyconnect-{baseline-python,baseline-swift,focused,swift-first,swift,python,sockets,native-simulator,native-iphone,ui,legacy-video}.log`; generated decoded artifact is `build/EasyConnectPattern/hello-450nk-decoded.png` in the source worktree. The first build attempt before creating the test directory and focused-test compiler corrections are not counted as PASS. No tag, upload, hosted CI, signed phone install or primary integration is claimed by this candidate record.
