# Hardware integration evidence

## EC-BIKE-018 Connection timing follow-up

The owner reports a good connection on the updated MVP and estimates initial connection takes about a minute. Connection setup may explain the apparent hang. No timing trace or separate observation of UI responsiveness during setup confirms the cause. Automatic recovery remains unverified.

## EC-BIKE-017 Pairing and recovery control

The owner reports the simplified pairing flow worked. The recovery control again caused a hang, apparently after connecting to the bike. The cause and duration remain unconfirmed. Check the replacement Settings row before and after joining, with sharing off. A responsive row alone does not demonstrate automatic network recovery.

## EC-BIKE-016 Owner diagnostics confirmation

The owner reports “all diagnostics checks passed.” This is the extent of the latest report. No individual results, installed revision or installer attestation were supplied. Automatic recovery and extended physical endurance remain separate checks.

## EC-BIKE-015 Recovery toggle responsiveness

The owner reports that the recovery toggle no longer hangs the screen. This observation does not establish the installed revision, automatic recovery or diagnostic export behavior.


## EC-BIKE-014 Connection and recovery-toggle retest

The owner reports that the initial connection freeze appears resolved on the
2024 450NK. Stop followed by a direct restart succeeded, and Apple Maps
projected. Readability, orientation and duration were not reported. Before
sharing, the first toggle of Retry once if disconnected made the whole screen
unresponsive for several seconds. Automatic recovery remains unproven.

The subsequent UI change keeps the recovery warning visible in the toggle row
to avoid conditional layout changes. Its effect on the reported hang awaits
owner retesting. The earlier EC-BIKE-013 observation remains historical.


## EC-BIKE-013 Five-minute projection and first connection delay

The owner completed a five-minute mirroring session and reported nominal results. Quick disconnects followed by manual starts worked. Automatic retry was not tested. On the initial connection the app can appear frozen after approving Share Entire Screen and before dashboard video starts. Force-quitting and relaunching generally restores progress. This narrows the interval to post-consent startup. Which capture or connection stage stalled, the exact installed revision and sustained frame statistics remain unknown. This is a short physical observation on the owner's 2024 450NK. It does not establish 30-minute endurance or identify the cause of the delay.

## EC-BIKE-012 Intermittent repeated media start

The owner reported multiple one-minute runs, mostly successful. An intermittent no-video start showed Streaming, protocolViolation, Media Control, Unexpected command order, wake accepted, handshake 5/5 and last command Media 112. Established streams appeared stable. The installed commit and exact command sequence were not captured. The owner deferred extended parked testing due to battery and idling concerns.

A Mac regression reproduced invalidTransition when a second 112 arrived with the first 113 still pending. A second path rejected a start with paced pulls outstanding. Both now have ordered reply coverage. This is a matching reproduction, not proof of the exact bike timing. For a short voluntary retest, record Media starts and whether video appears, then stop. The 30-minute physical requirement remains open.

## EC-BIKE-011 Gate 5 live lifecycle confirmation

The owner confirmed the updated prompt, early stop with normal TFT restoration and manual restart without rejoining Wi-Fi. Locking the phone stops sharing. Together with EC-BIKE-010, this completes Gate 5 on the 2024 450NK.

Starting screen sharing immediately after joining Wi-Fi also produced an apparent freeze and a deadline error. A manual retry succeeded. The failing stage, elapsed time and UI responsiveness were not measured. Track this separately during Gate 6. No automatic reconnect or unlocked 30-minute session has been verified.

## EC-BIKE-010 First live Waze projection

The owner reported Session Completed, 5/5 handshake, 800 × 400 @ 30 negotiated video and no reported errors on the 2024 450NK. Waze was upright and readable, including in landscape. The TFT returned to normal at 60 seconds. This demonstrates the Gate 5 Waze-to-TFT path. The reported rate is the video configuration. Delivered frame rate and latency were not measured.

Before consent, the app appeared frozen for several seconds. The owner switched away and returned before the system prompt appeared. The initial implementation in `7ef740e` requested the picker from a dismissing confirmation dialog. Inline confirmation removes that overlap. The cause and physical retest remain open. Verify prompt presentation without leaving the app, cancellation before sharing, early stops, and fresh manual restarts before extending the session.

## EC-BIKE-009 Gate 4 lifecycle confirmation

The owner confirmed all three follow-up checks on the 2024 450NK. The white marker moved. The TFT returned to normal after the timed pattern and after manual Stop. Starting the pattern again succeeded without reconnecting Wi-Fi. Together with EC-BIKE-008, this completes the Gate 4 generated-pattern milestone. No live phone screen, map projection, long-duration reliability or release acceptance is claimed.

## EC-BIKE-008 First visible 450NK pattern

The owner confirmed HELLO 450NK appeared on the 2024 450NK TFT with no errors. Pattern handshake reached 5/5, start arrived on media control and frame pulls arrived on media data. This meets the Gate 4 synthetic display target. The split-route implementation was introduced in `ca3be54`. The installed build SHA was not independently verified. The previous run established the requested 800 × 400 canvas.

Motion, normal TFT restoration after timeout and manual Stop, and a manual restart remain to be confirmed. Live mirroring has not been tested on the motorcycle.

## EC-BIKE-007 Start on media control

The owner reported 5/9, Media 112 on media control and unsupportedCommand. The 204-byte capture request specified 800 × 400, FPS 0, encoder 2 and codec support 2. The phone selected 800 × 400 at 30 fps. No raw request was collected. Start on control is observed. The pull socket remains unknown.

The updated foreground pattern uses the [five required steps](EASYCONNECT_PROTOCOL.md#450nk-pattern-start). During the next parked test record Pattern handshake, Start on, Pull on, frame counts, last command, failure detail and whether the TFT shows motion and restores its normal display.

## EC-BIKE-006 Media capture request at 4/9

The owner reported Media control unsupportedCapture on Media 16 at 4/9. PXC commands seen were 0x10000, 0x10010, 0x10690, 0x20000, 0x10470, 0x10450, 0x103b0 and 0x104a0. The dashboard opened media control without a recorded CHECK_SN or version exchange yet. Neither the exact installed revision nor the requested video values were available.

The original parser rejected a synthetic zero FPS request with the same error. Geometry or encoder could also explain the device result. The dashboard test now treats FPS as a hint. Record Requested video, Requested encoder, Codec support, Media 16 bytes, Video, stage, missing steps and last command on the next parked run. Do not collect the raw body.

## EC-BIKE-005 Clock query at 3/9

Owner reported PXC 0x10450 at 3/9 and no dashboard image. No payload or exact installed revision was collected. The reference identifies this as a clock query. The updated [standard Car handshake](EASYCONNECT_PROTOCOL.md#dashboard-notifications) covers the documented notification burst and clock sync before video. An acknowledgement contributes no additional handshake step.

For the next parked test, note the dashboard clock before and after the run. Record the first image, motion and restoration if visible. On failure report stage, detail, missing steps and PXC commands seen. No QR, payloads, addresses or credentials are needed.

## EC-BIKE-004 PXC 0x10470 at 3/9

The owner reported 3/9, last command PXC 0x10470, protocolViolation and no TFT output. The installed revision and detailed error were not confirmed. A synthetic 0x10470 reproduced unsupportedCommand locally. The [reference 800NK profile](https://github.com/zanderp/open-cfmoto/blob/0abbe2a70119d6dd46ac6b8a0715ff267fcdb316/app/src/main/java/dev/zanderp/opencfmoto/BikeProfile.kt#L443-L458) describes a voice grammar notification. The app replies with an empty 0x10471 and ignores the body. This does not enable voice features or advance readiness. Physical acceptance remains pending.

## EC-BIKE-003 PXC 0x103b0 at 3/9

The owner reported 3/9, last command PXC 0x103b0, the same general failure and no display output. The precise error detail and installed revision were not confirmed. Local reproduction raised unsupportedCommand. The [reference legacy profile](https://github.com/zanderp/open-cfmoto/blob/0abbe2a70119d6dd46ac6b8a0715ff267fcdb316/app/src/main/java/dev/zanderp/opencfmoto/BikeProfile.kt#L406-L441) delegates to a [notification handler](https://github.com/zanderp/open-cfmoto/blob/0abbe2a70119d6dd46ac6b8a0715ff267fcdb316/app/src/main/java/dev/zanderp/opencfmoto/BikeProfile.kt#L564-L581). Trial an empty 0x103b1 reply for this exact command. Its meaning and acceptance remain unconfirmed. No payload was collected.

## EC-BIKE-002 Wake accepted and speed query received

The owner reported Wake accepted Yes, Handshake 2/9, Negotiating protocolViolation, PXC control invalidPayload and last command 0x10690. The two recorded steps were PXC control selection and local identity reply preparation. Dashboard acceptance of the identity and video remain unverified. The installed revision was not independently checked.

The speed-query handler rejected any nonempty request. An invented binary body reproduced invalidPayload. The corrected handler ignores the bounded request body and sends an empty 0x10691. No bike payload was collected. Repeat the parked test and record the next command, missing steps and TFT behavior.

## EC-BIKE-001 Wake timeout

The owner reported Session Failed, deadline, Wake accepted No, Handshake 0/9 and blank remaining fields. The installed revision was not independently verified. No accepted wake or decoded command was observed. The previous build did not distinguish listener setup, TCP connection, send completion or a partial response. The next parked test uses a single connection to the Bonjour service and records those stages. The cause remains unknown.

## WIFI-PHONE-002 EasyConnect endpoint reached

The owner reports that IP Address and Subnet Mask were populated, Router was blank, and **Find Dashboard** returned **Endpoint check passed** on the 2024 450NK network. No address values were collected. The feature was introduced in `fa1c3c9`. The installed revision was not independently verified.

The successful path checks the exact QR SSID, discovers a local EasyConnect Bonjour service, reaches TCP ready over Wi-Fi, closes the socket without application data and confirms the SSID again. The advertised port was not recorded. Use fresh discovery for the next session. This outcome leaves dashboard identity, wake response, phone callbacks, video and the earlier Join Wi-Fi hang unverified. The next hardware check needs a dedicated wake and callback flow with the phone listeners ready before wake.

## WIFI-PHONE-001 Existing network verified

On the 2024 450NK the owner reported a successful QR import, a matching visible network name and an unresponsive app during Join Wi-Fi while iOS indicated a connection without internet. On a subsequent run, Verify Current Wi-Fi returned Wi-Fi verified without freezing. This confirms the app observed the exact QR SSID on that run. It leaves the original join hang, configuration ownership, TCP reachability, authentication and display output unresolved.

The host observed a paired, wired iPhone 17 Pro with OpenCFMoto running. No historical hang trace or installed revision was obtained. The read-only flow introduced in `2b0995d` skips hotspot configuration and TCP. Next, check for a Router entry on the bike network and test the known private gateway as a candidate on TCP 10930. Keep credentials and addresses private. Prior records below predate this observation.

The owner reports successful phone installation, increasing capture counters, Idle after system stop-sharing, apparent capture interruption when locking and successful manual restart with a reset counter; see CAP-PHONE-001 through CAP-PHONE-004 below. On 2026-10-05 the owner also reports a LAN receiver PASS with 227 decoded frames at 800 x 384 in CAP-PHONE-005. Later records complete [bounded finite Gate 3 acceptance](verification/GATE_3_READINESS.md#final-acceptance). On 2026-10-06 the owner reports a twelve-frame physical phone-to-Mac synthetic EasyConnect PASS in [EC-PHONE-001](#ec-phone-001-synthetic-easyconnect-pattern-pass), following the [reviewed preparation](verification/EASYCONNECT_SIMULATOR.md#final-review-and-integration). Gates 4–6 remain open and no motorcycle test is reported. These phone observations are owner-reported, not agent-operated physical runs.

The subsequent navigation attempt fails immediately when leaving OpenCFMoto, despite full-display selection; the phone reports an encoder stop in CAP-PHONE-006. The foreground decode PASS remains valid for its reported scope, not cross-app navigation.

CAP-PHONE-007 adds the diagnostic numeric result: invalid VideoToolbox session (`-12903`) and receiver peer EOF after 110 decoded frames. The reason the native session became invalid remains unproven.

## Planned test setup

User-reported availability, 2026-10-04:

| Item | Reported setup |
|---|---|
| Phone | iPhone 17 Pro, iOS 27.0.1 |
| Motorcycle | 2024 CFMoto 450NK; exact model confirmed by owner 2026-10-06; California previously reported |
| MotoPlay pairing QR | Not on hand yet; no real pairing data collected |
| TFT firmware / market variant | Not recorded yet |

The phone meets the project's minimum iOS version. The inventory alone is planning information; the separate run record below adds the owner's installation/metadata observations, not pairing or projection evidence. Continue protocol/simulator development using the invented fixtures; collect the real QR and TFT details when beginning motorcycle integration. Phone installation and capture-to-simulator testing do not require the motorcycle QR.

## Run records

For each run record test ID, exact app commit, Xcode, iOS, phone model, bike year/market/firmware, setup, permissions, capture source, negotiated dimensions/FPS, duration, reconnects, stop/restoration behavior, result, and sanitized diagnostic path. Use product TESTING_GUIDE.md procedures while stationary. Never commit screen recordings or real QR credentials.

### CAP-PHONE-001: Initial Metadata

Reported by the owner in this chat on 2026-10-04, after the physical installation checklist. No phone UI, stream, signed package or diagnostics was independently inspected by the agent.

| Item | Observation / evidence boundary |
|---|---|
| Installation | Owner: "Installation worked" |
| Frame delivery | Owner reports counter increased; count, duration and rate not supplied |
| Buffer dimensions | Owner reports 800 x 384; matches probe request, not bike negotiation or native phone resolution |
| Pixel format | Owner reports `34323066`; UI displays hexadecimal, interpreted as `0x34323066` / FourCC `420f` |
| Planes | Owner reports 2 |
| Phone / iOS | Previously reported iPhone 17 Pro / iOS 27.0.1; OS build not supplied |
| Installed source | Exact installed revision not supplied; current checkout before this record is `29c6faf8ed8dd8e6e047e3700dc3328705cf515b` with owner-local project/signing edits, not proof of installed SHA |
| Xcode / signed values | Development Mac has Xcode 27; exact build used and installed signed capabilities not supplied; local owner signing changes are left untouched/uncommitted |
| Source / consent | Owner subsequently confirms Full Display selected; see CAP-PHONE-002. Exact prompt/cancel behavior not supplied |
| Stop / restart / system revocation | Not yet reported |
| Navigation foreground / lock / rotation | Not yet reported |
| Encoder / receiver / bike | Not exercised by this metadata-only probe; no projection claim |

Interpretation: the owner's observations support initial on-device sample delivery through the probe. Apple's [bi-planar full-range format](https://developer.apple.com/documentation/corevideo/kCVPixelFormatType_420YpCbCr8BiPlanarFullRange) is 8-bit Y'CbCr 4:2:0. The installed iPhoneOS 27 SDK's `CoreVideo.framework/Headers/CVPixelBuffer.h` declares it as `420f`, matching the reported hexadecimal code and two planes. Format interpretation is separate from observation; no image-content fidelity, color conversion or encoder acceptance has been tested.

Next: confirm Full Display selection and prompt/cancel behavior; verify in-app Stop freezes counters and fresh consent restarts; compare counts before/after two stationary minutes in Maps/Waze with screen on; verify system stop-sharing prevents automatic restart. Record actual before/after counts, phase, orientation and any code. Do not submit screen recordings, destinations or signing credentials.

### CAP-PHONE-002: Panning And System Stop

Follow-up owner report in this chat on 2026-10-04: status is now Idle, count is 4374 after around one minute of panning, and the owner used the system stop-sharing control. The owner subsequently identified the navigation app as Google Maps and explicitly confirmed Full Display was selected in the probe. App version, initial count, precise session duration, installed SHA and signed values were not supplied. Requested Full Display scope is owner-confirmed; returned-filter scope and actual map pixels are not independently inspected. Do not divide the cumulative count by the approximate panning duration to claim FPS or sustained background delivery. This is not an Apple Maps/Waze result.

The observed Idle state is consistent with the intended system-stop handling. Post-stop counter stability, absence of automatic restart over a measured interval, in-app Stop and fresh-consent restart remain to be explicitly reported. No receiver decoded any frames; changing map content and continuity were not independently observed. Lock/screen-off behavior is not tested.

Next lock probe, while stationary: start a fresh Full Display session, note the count, open a navigation app, lock for 30 seconds, then unlock/return and record phase, before/after counts and any code. Stop through the system if sharing remains active. Additional frames alone cannot establish that the map remained rendered while locked; lock-screen/blank content would require independent live receiver inspection later. Until that evidence exists, plan for unlocked, screen-on use; reduced brightness is distinct from locking.

### CAP-PHONE-003: Apparent Lock Interruption

Owner reports in this chat on 2026-10-04: "Locking the phone appears to stop the screen capture", followed by "It returns the state to idle". These report apparent interruption and return to Idle, not merely a frozen counter. No SDK callback/error or universal iOS limitation is established. Lock duration, capture scope, before/after counts, displayed error code, measured automatic-resumption behavior and fresh-consent restart result are not supplied. The agent did not inspect the device or received pixels.

Current support boundary: treat locked/screen-off use as unsupported for this setup and plan for an unlocked, screen-on phone. The reported Idle state is consistent with the app's terminal-session handling; exact SDK callbacks remain unobserved. Do not add automatic capture restart. Next: after unlocking, verify user-initiated Start with fresh consent resumes increasing counters and record any displayed code. No Gate 3 completion or receiver/TFT acceptance follows from this report.

### CAP-PHONE-004: Manual Restart And Counter Reset

Owner follow-up in this chat on 2026-10-04: "It works when restarting but it resets the counter". In context this reports successful manual restart after the lock-to-Idle test, with the counter reset. Exact counts, scope, displayed consent flow, restart duration, installed revision and callback/error details were not supplied; the agent did not inspect the phone.

The reset is intentional per-session behavior, not a defect indicated by this report. `ScreenCaptureProbe.start` resets the metrics and published snapshot before a new picker request; `CaptureMetrics.begin` initializes a fresh snapshot for the new generation. Prior-session callbacks remain rejected rather than contributing to the new count. No lifetime/aggregate counter exists. App behavior is unchanged.

This supports owner-reported manual recovery after locking; it does not establish automatic recovery, sustained background capture, displayed map fidelity, encoder/receiver success or Gate 3 completion. The navigation app is now identified as Google Maps with Full Display selected. Remaining phone checks include cancellation/in-app Stop and measured post-stop counter stability. Keep the phone unlocked with the screen on. The next integration needs the deferred Gate 2 media tests and actual capture encoding/independent receiver decode, not a completed Gate 3 claim from metadata alone.

### CAP-PHONE-005: LAN Receiver Decode

Owner reports the following result in this chat on 2026-10-05, after the integrated LAN revision's phone-to-Mac checklist:

```json
{"result": "PASS", "decoded": 227, "width": 800, "height": 384}
```

| Item | Observation / evidence boundary |
|---|---|
| Receiver result | Owner-reported PASS; 227 independently decoded frames at the expected 800 x 384 test geometry |
| Interpretation | In the documented receiver, PASS follows TLS/token authentication, bounded media parsing, per-frame decoder acknowledgments with matching geometry, sending STOP and successful decoder exit; this interpretation comes from source, not an agent-observed run |
| Phone / iOS | Previously reported iPhone 17 Pro / iOS 27.0.1; not reconfirmed for this run |
| Installed source | Checklist targeted local main `288b03b`, merge `ad068e3`, reviewed executable source `7b1ab0c`; exact installed revision, command and signed capabilities were not supplied |
| Source / foreground app | Owner: "I just had the app open"; no Google Maps foreground/panning claimed for this run. App identity and selected capture scope are not explicit; earlier metadata-only Google Maps / Full Display evidence is separate |
| Prompts / network | Successful connection is supported by the reported result; exact Local Network/capture prompt behavior and network setup are not separately reported |
| Duration / rate | Actual duration and receiver arguments not supplied; no FPS or sustained-throughput claim is derived from 227 frames |
| Pixels / format | Headless decode, not visual inspection; this run's pixel format, map content, orientation and changing-content fidelity are unconfirmed |
| Completion / stop | Owner: "it did return to idle after the receiver test completed". Receiver source sends STOP before PASS; the observed Idle state is consistent with terminal-session handling, but sharing-indicator termination and measured counter stability were not separately reported |
| Restart / lock | In-app/system Stop, lock and fresh-consent restart are not yet reported for this LAN revision |
| Privacy / bike | Only sanitized counts/geometry supplied; no receiver code, screen recording, signing values, real QR or TFT evidence collected |

This is the first owner-reported physical phone-to-Mac decode success, beyond metadata counters, with return to Idle after finite receiver completion. It does not complete Gate 3 visual/navigation or full lifecycle acceptance. Next: run a new receiver/code and fresh Full Display capture consent, switch to Google Maps and pan while keeping the phone unlocked/screen on, then report the result and final phone state. Separately check in-app/system Stop, lock and restart using fresh codes/consent. Native live preview remains an implementation follow-up before visual-content acceptance. Continue stationary testing; no QR is needed.

### CAP-PHONE-006: Immediate Encoder Stop When Leaving App

Owner reports in this chat on 2026-10-05 that leaving OpenCFMoto to open Google Maps produces:

```text
STOPPED: receiver/authentication/decode deadline or peer stop; no recording was saved.
```

Follow-up confirms Requested source was Full Display and the system picker said to share the entire screen. The receiver result appears immediately after leaving the app; on returning, the phone displays "Capture Encoder Stopped". The final phase, decoded count, exact installed revision, native encoder status, input format/geometry at failure and sharing-indicator state were not supplied. No Google Maps foreground decode or visual-content success is claimed, and no run was agent-observed.

Source interpretation: the phone's generic encoder message originates in `CapturedVideoSession.encode`'s catch path, which closes admission, purges encoded output and cancels transport. A downstream peer disconnect can therefore explain the Mac's generic STOPPED result; it does not establish an authentication failure. The original catch discarded whether the cause was native submission/callback/flush failure, an invalid input, frame drop, missing output or encoded-data validation. There is no explicit app-background stop hook. The built-product `screen-capture` declaration and Apple's documented full-display background route do not prove this custom encoder path works.

Diagnostic follow-up, source `7e734971bbfab5af5d03d05aa62cd9d659896154`: phone errors now include only fixed encoder categories or a numeric framework status; frame-drop flags are distinguishable from missing output. Mac STOPPED output adds only fixed stage/reason, validated decoded count and elapsed time since receiver run began. No arbitrary error descriptions, pixels, tokens, destinations or signing values are emitted. Terminal failure policy is unchanged; this is not a background fix or proof of a particular native cause.

Next: reinstall the diagnostic revision, start a new receiver/code with fresh Full Display consent, wait for Capture/Connected, then return Home without opening Maps. Report the first detailed phone error, final Status, complete/encoded/sent counts, format/dimensions, sharing-indicator state and Mac STOPPED JSON. Keep the phone unlocked; do not force-quit the app. If Home survives, repeat separately with Google Maps. Confirm installed source locally, never share the code or screen recording. Do not infer lock support, automatic restart or Gate 3 completion.

### CAP-PHONE-007: Invalid Encoder Session And Peer EOF

Owner reports in this chat on 2026-10-05:

```text
Capture Encoder Stopped (framework error -12903)
```

```json
{"result": "STOPPED", "stage": "media_header", "reason": "peer_stopped", "decoded": 110, "elapsed_seconds": 19.429}
```

In the installed iPhoneOS 27 SDK, `VTErrors.h` maps `-12903` to `kVTInvalidSessionErr`. The reported phone error identifies a native framework invalid-session status, but the installed diagnostic revision did not distinguish submission, callback, completion or other native operations. Mac `media_header` / `peer_stopped` means it observed EOF while waiting for another length header after 110 validated decodes; prior authentication/media delivery therefore succeeded in this reported run. The app's encoder failure closes transport, consistent with this EOF. Neither result identifies who invalidated the native session or proves a general iOS background limitation.

The receiver's 19.429 seconds includes connection wait from the start of its run, not measured background lifetime or transition latency. No FPS is calculated. Owner follow-up confirms this detailed-error run failed on returning to the Home screen, before opening Google Maps. This isolates the observed trigger to leaving OpenCFMoto, not Maps startup, without proving the native cause. The checklist targeted main `853f6d8` / diagnostic source `7e73497`; exact installed source, current input format/geometry, final phase and sharing-indicator state were not supplied. Full Display / entire-screen selection was confirmed for the preceding transition failure, not separately reconfirmed here. This is an owner report, not an agent-observed device run.

Recovery candidate `c50933368aef885593344fb64c0706b92c031d65` changes only the encoder within a still-active capture attempt: one allowance for invalid-session status from submission/callback/completion, failed-sample discard, unsent prediction-chain purge, old encoder disposal, and a fresh encoder on the next admitted sample with required SPS/PPS/IDR. Capture/transport are not restarted, generations and format constraints remain, Stop is terminal, and initial/replacement creation, repeated or other failures remain terminal. A packet already handed to the serial transport cannot be retracted; it remains ordered before recovery output. This is a test candidate, not a demonstrated phone/background fix.

Next: reinstall the reviewed recovery revision and run a fresh receiver/code with Full Display consent. Return Home first, unlocked and without force-quitting. Report receiver result, final phone Status, Encoder resets, Reset operation and any detailed red error. Only if Home survives, run Google Maps separately with a fresh receiver/code/consent and pan. Verify in-app/system Stop afterwards; no recording or QR is needed. Full Gate 3 visual/navigation/lifecycle acceptance remains open.

### CAP-PHONE-008: Receiver PASS With Google Maps Opened

Owner reports in this chat on 2026-10-05, after the recovery-candidate reinstallation handoff:

```json
{"result": "PASS", "decoded": 593, "width": 800, "height": 384}
```

Owner also reports that the test did not fail when Google Maps opened. This is one reported run, despite the result being repeated in chat. It supports a successful finite phone-to-Mac decode run that included leaving OpenCFMoto and opening Maps, unlike the prior Home-transition failure. In the documented receiver, PASS follows bounded decode/geometry checks, finite STOP and decoder completion; that is a source interpretation, not an agent-observed device run.

The handoff targeted primary main `d8432003b47bfd7a4064a99f9bf5451463579213`, merge `b53d04b`, approved executable source `06bb25e`; exact installed revision was not supplied. Previously reported iPhone 17 Pro / iOS 27.0.1, Full Display selection and entire-screen consent were not separately reconfirmed for this run. Owner follow-up reports `Encoder resets: 1` and `Reset operation: submit`. In the reviewed implementation these fields record the single replacement allowance reserved for eligible invalid-session submission failure. Together with the PASS, this supports recovery-path use and successful completion in this reported run. The exact reset timing relative to Home/Maps was not supplied; do not infer its underlying native cause or a general background guarantee. Asked whether the phone automatically returned to Idle when the receiver finished, the owner confirms "It returned to idle". This supports completion-to-Idle handling; sharing-indicator termination, measured counter stability and absence of automatic restart were not separately reported.

Panning, how long Maps remained foreground, receiver duration/arguments, rotation and visual map content were not supplied or inspected. No FPS, uninterrupted content continuity, long-duration reliability or locked/screen-off support is inferred from 593 decoded frames. The headless receiver does not prove that decoded pixels showed Google Maps. No recording, token, destination, signing values, QR or TFT evidence was collected; Gate 3 visual/lifecycle acceptance remains open.

Next: native live preview for visual-content acceptance, followed by a separate stationary Google Maps panning run with a fresh receiver/code and Full Display consent, unlocked/screen on. Record counts/geometry, final phase/reset metadata and local visual observations without recordings. Check sharing-indicator termination, in-app/system Stop and measured counter stability separately. No Gate 3 completion follows from the finite decode/recovery/completion-to-Idle result alone.

### CAP-PHONE-009: Live Preview PASS With Sideways Landscape Content

Owner reports in this chat on 2026-10-05:

```json
{"result": "PASS", "decoded": 653, "width": 800, "height": 384}
```

The final phone receiver state was Stopped and its capture phase was Idle. These are distinct fields and are consistent with the finite receiver completing. The owner says the cast is generally working, but changing phone orientation leaves the preview sideways with large black bars at its left and right. Asked whether landscape text was upright but narrow or sideways, the owner confirms "The whole thing is sideways". This is owner-observed live visual behavior, not an agent-observed screen or complete visual acceptance. Exact installed revision, current scope/consent, reset count, duration, panning/readability/color, sharing-indicator termination and measured terminal stability were not separately supplied. No FPS or general background guarantee is inferred.

Source diagnosis: ScreenCaptureKit's per-frame `videoOrientation` was copied only to the metadata counter and discarded before H.264 encoding. The Mac receives raw decoded pixels with no orientation field. The orientation follow-up applies the documented EXIF transform and fits the reported content rectangle before encoding, while preserving the 800 x 384 wire geometry and original BGRA/NV12 format. Host synthetic verification is not evidence that this new source fixed the actual phone. Reinstall the reviewed candidate before repeating portrait -> landscape in both directions -> portrait with a fresh code and Full Display consent, stationary and unlocked. Report visual rotation, residual bars, result and final phase/reset/error fields in words; do not share pixels or credentials. Gate 3 remains open.

### CAP-PHONE-010: Orientation Rerun PASS But Metadata Not Observed

Owner reports after the orientation-reinstall handoff on 2026-10-05:

```json
{"result": "PASS", "decoded": 663, "width": 800, "height": 384}
```

Phone final Status was Idle and Receiver was Stopped. The owner supplies a screenshot that qualitatively confirms sideways map content in a narrow central region with large black side bars. The agent inspected that user-provided attachment in chat; no new copy, crop, recording, repository image or identifying map details were retained. Unlike the earlier headless evidence, this is supplied visual evidence of an unresolved orientation defect, not successful visual acceptance.

Asked about the phone metadata row, the owner says the final Orientation is "Not observed" and stays that way while testing. The prior source reads orientation only from the per-sample attachment array; nil causes upright fallback. This report is consistent with that reader not receiving an orientation value. It does not prove that buffer-level metadata contains the value, that iOS supplies it at all, or that the exact reviewed revision was installed. The handoff targeted primary main `a587cd9` / approved orientation source `4f7e0e6`; exact installed SHA, testing both landscape directions, reset fields, scope/consent and sharing-indicator stability were not separately confirmed. PASS/Idle establishes finite decode/completion, not rotation fidelity, FPS or background reliability.

The next candidate resolves the three known layout keys from both per-sample and buffer-level Core Media attachments, validates both sources and rejects malformed/conflicting duplicates. It adds bounded, session-retained numeric/fixed-category diagnostics under Video Layout: revision 2, orientation source, orientations seen, missing orientation count, normalized frame count and content pixel dimensions. The reader still defaults only when orientation is truly missing from both locations. This is a candidate fix for an unconfirmed metadata-location hypothesis, not another demonstrated phone fix. Reinstall reviewed integrated source, confirm Layout revision 2, test portrait/both landscape directions/portrait privately, then report result and those rows after completion without further screenshots or credentials. Gate 3 stays open.

### CAP-PHONE-011: Buffer Orientation Observed But Both Landscapes Upside-Down

Owner reports after the attachment-reader reinstallation handoff on 2026-10-05:

```json
{"result": "PASS", "decoded": 671, "width": 800, "height": 384}
```

Phone diagnostics: Orientation Source Buffer; Orientations Seen 1, 6, 8; Missing Orientation 0; Normalized Frames 779; reported "Context Pixels" 177 x 384. The app's row is named Content pixels and records the latest validated source region before rotation/fit, not wire/output dimensions. No correction to the owner's label or inference about every frame's geometry is needed. The owner reports rotation now appears in the preview but landscape is upside-down, and confirms this happens in both directions. Final Status remains Idle and Receiver Stopped.

These owner-observed fields support the buffer-level reader obtaining orientation and the finite attempt returning to Idle; they do not prove full visual acceptance. Missing count covers admitted processed inputs, not all callbacks; normalized count includes crop/fit and need not equal decoded/sent count. The handoff targeted primary main `b78a00a` / approved source `371026f`; exact installed SHA/revision row, current scope/consent, reset/error fields, duration, panning/color/readability, sharing-indicator termination and measured stop stability were not separately supplied. No new image, recording, credential, destination, QR or signing values were collected.

Diagnosis is an inference from both quarter-turns producing an upside-down residual, not a new vendor guarantee: direct 6/8 correction appears to rotate in the source direction rather than undo it. The candidate swaps only the applied quarter-turns 6 -> 8 and 8 -> 6, preserving raw metadata/counters, other transforms, crop/fit/color, format/pool, Stop, single-reset budget and transport. An independently constructed known-upright BGRA/NV12 fixture fails with old mapping and passes with the candidate after actual sample-buffer reading, encoding and independent decoding. Synthetic fixtures establish the modeled inverse direction, not an observed phone fix. Reinstall reviewed integrated revision 3, repeat portrait/both-landscape/portrait with a fresh private preview/code/Full Display consent and report visual uprightness plus retained diagnostics/result/final status. Gate 3 remains open.

### CAP-PHONE-012: Correct Orientation With Unchanged Source Content Dimensions

Owner reports on 2026-10-05 after the landscape-correction handoff:

```json
{"result": "PASS", "decoded": 633, "width": 800, "height": 384}
```

Final phone Status is Idle and Receiver Stopped. The owner says the result is good and orientation is correct, but notices Content pixels does not change in landscape. The repeated message around the interrupted turn describes one reported run, not two. This supports corrected visual orientation and finite completion in that run. Exact installed SHA/revision, an explicit per-direction/portrait-return breakdown, actual content dimensions for this run, source/seen/missing/reset/error fields, panning/duration/color/readability, sharing-indicator termination and measured stop stability were not separately supplied. The handoff targeted main `9c06c3b` / approved source `75ced4e`. No complete Gate 3 acceptance is inferred.

Content pixels records the pre-orientation source crop and is not required to change when only orientation metadata changes. The earlier 177 x 384 reading is not automatically attributed to this run. The preceding owner question reports extreme blur despite 800 x 384 output: the old capture request is also 800 x 384, so a portrait-shaped source can lose detail before rotation/enlargement. This is a source-path diagnosis, not measured phone image quality or a per-frame resolution observation.

The quality follow-up requests 800 x 1600 only in LAN mode, retains 800 x 384 encoding/receiver geometry, validates actual bounded source dimensions because iOS may cap requests to native resolution, and adds revision-4 upright dimensions/fit-scale diagnostics. Synthetic detail/color/geometry tests do not prove improved phone sharpness, native requested-size delivery or performance. Reinstall reviewed integrated source, confirm revision 4, compare portrait/both landscapes locally and let the finite receiver finish while Maps remains landscape before returning to the app for retained source/upright/fit values. Report words/numbers only, not screenshots or credentials. Gate 3 remains open.

### CAP-PHONE-013: Legible Larger Source With Receiver Timeout

Owner reports on 2026-10-05 after the source-resolution handoff:

```json
{"result": "STOPPED", "stage": "media_header", "reason": "timeout", "decoded": 691, "elapsed_seconds": 43.899}
```

Phone Frame Metadata Dimensions is 800 x 1600; Content pixels 736 x 1600; Upright pixels 1600 x 736; Fit scale 0.5. The owner says the output is now sharper and legible. These reported values support larger captured input and a landscape crop rotated before downsampling, unlike the earlier undersampled path. At the fixed 800 x 384 output, the numbers imply 800 x 368 fitted content and 16 pixels of total vertical padding; this is geometry calculated from diagnostics, not an inspected screen image or native TFT claim. Unchanged raw crop dimensions are expected. Exact installed SHA/Layout revision, per-direction breakdown and color/crop fidelity were not separately supplied; the handoff targeted main `e3cfeca` / approved source `7b404a7`.

Asked about completion, the owner reports final Status Idle, Receiver Stopped, Encoder resets 1, Reset operation submit and error text `receiver test stopped (connection)`. They confirm the preview was still moving until it stopped and closed and no timeframe was specified. The usual receiver default is 30 seconds after connection acceptance, while elapsed reporting includes waiting for the phone; 43.899 seconds is not the capture duration or a measured frame rate. One submit reset supports recovery-path use in this run, not its underlying native cause or general background reliability. Idle/Stopped supports terminal handling, but the Mac result is STOPPED, not PASS; sharing-indicator termination and measured post-stop counter stability remain unreported.

The receiver has a reproducible finite-duration boundary defect: expiry while waiting for an empty next-frame header after decoded media bypasses normal STOP/finalization. The report is consistent with that defect, not proof of its cause rather than a genuine idle timeout. The [Mac-only duration candidate](verification/CAPTURE_RECEIVER_DURATION.md) separates those cases without treating partial/in-flight media, decoder failure, early idle timeout or no frames as successful completion. No phone reinstall is needed for this receiver-only correction. Rerun privately with a fresh code/consent and report finite result/terminal fields/movement. No screenshot, recording, credential, location, signing value, QR or TFT evidence is collected; Gate 3 remains open.

### CAP-PHONE-014: Clean Receiver Completion After Duration Correction

Owner reports on 2026-10-05 after the Mac-only duration-fix handoff:

```json
{"result": "PASS", "decoded": 672, "width": 800, "height": 384}
```

Final phone Receiver is Stopped and Status Idle. The owner reports the error/status text `receiver test finished` and no other current errors. This supports successful independent decode/finalization and completion-to-Idle in this finite run, unlike the prior STOPPED/connection-error result. The reported finish text is consistent with normal completion, not a new encoder/connection fault. The handoff targeted main `76043ef` / approved Mac source `016a3c3`, retaining phone source `7b404a7`; exact executed/installed revisions and Layout revision were not separately supplied.

This is a separate run from CAP-PHONE-013. That earlier report supplies larger-source dimensions and sharper/legible moving preview, not this run's source/upright/fit values, reset count, motion, duration/arguments, consent scope, per-direction/color/crop checks or frame rate. The new PASS supports the duration-fix completion follow-up but does not prove which expiry path occurred or the prior timeout's cause. Sharing-indicator termination, measured post-stop counter stability, in-app/system Stop with LAN delivery, fresh-consent restart and Waze foreground coverage remain unverified. No agent-run capture, pixel inspection, credentials, destination, recording or signing values are collected. Gate 3 and sustained/TFT acceptance remain open.

Next: stationary fresh-code/fresh-consent runs for in-app Stop and system stop-sharing, stopping early before the finite receiver ends. Expect a Mac STOPPED result, phone Idle/Stopped, disappearance of sharing indication, counters unchanged over a ten-second observation and no automatic restart. Test manual restart with another fresh receiver code/consent; confirm a new per-session counter and finite completion. System-picker cancellation and required navigation-app coverage remain separate checks; locked/screen-off operation stays unsupported for this setup.

### CAP-PHONE-015: Early Stops And Manual Restart Behave As Expected

Owner reports on 2026-10-05 after the three-case lifecycle checklist:

| Case | Owner-reported Mac result |
| --- | --- |
| In-app Stop before finite completion | STOPPED |
| System stop-sharing before finite completion | STOPPED |
| Manually restarted session allowed to finish | PASS |

The owner says all tests seem to work as expected. Asked specifically about both early-stop runs, they confirm phone Idle/Stopped, disappearance of the sharing indicator and counters unchanged for ten seconds. They also confirm that the manually restarted session resets its counters. These observations support deliberate terminal handling, stable post-stop admission over the observed interval and successful manual per-session restart/completion. No implementation or reinstall is required by this report.

Counts, geometry, sanitized STOPPED reasons, reset/error rows, consent-dialog details and exact executed/installed revisions were not separately supplied. The prior 672-frame result and earlier source/readability/reset values are not assigned to these three cases. The handoff targeted main `ad7d2d4`, retaining approved Mac source `016a3c3` and phone source `7b404a7`. Ten-second counter stability and manual restart do not establish long-duration performance, every late-callback ordering or locked/screen-off operation. No credentials, screen pixels, locations, recordings or personal signing values are collected.

The owner separately confirms Waze is available; this is installation availability, not a Waze capture result. Next: cancel the Full Display picker in Metadata mode and require Idle/no frames/no sharing, then run a separate fresh-code/consent LAN preview with Waze foreground, portrait/both landscapes and locally checked motion/readability/color/crop. Record Mac result, final phone fields and observations only. Gate 3 remains open for those checks and revision-linked acceptance; sustained/TFT validation is separate. No new push or tag.

### CAP-PHONE-016: Waze PASS And Separate Picker Cancellation Confirmation

Owner reports on 2026-10-05 for the requested Waze foreground case:

```json
{"result": "PASS", "decoded": 761, "width": 800, "height": 384}
```

Final phone Status is Idle, Receiver Stopped, error none; the preview is readable, upright and moves. This supports the required Waze foreground capture-to-Mac path, independent decode/finalization and owner-observed visual continuity/uprightness in this finite run. It is not an agent-observed image, measured frame rate, color/crop measurement or thirty-minute/TFT acceptance. Exact executed/installed SHA, Layout revision, duration/consent/reset rows and a direction-by-direction breakdown were not separately supplied. The handoff targeted main `2dedc00`, retaining approved Mac source `016a3c3` and phone source `7b404a7`.

For the first requested case the owner initially reports Idle, Complete frames stopped at 937 and the sharing indicator stopped. Asked whether they cancelled before sharing or started sharing then stopped, they confirm the latter. That is another active-capture stop, not proof of picker cancellation: stopped-session counters are retained, so 937 is expected to remain until a new accepted Start request resets them. It is not a new cancellation bug or a source for the Waze decoded count.

The owner then separately confirms that cancelling the system picker kept everything as expected as well. In the preceding pre-sharing cancellation checklist, the expected result is Idle, zero admitted frames and no sharing indication. Record this as a separate owner-reported cancellation pass, not the 937-frame stop case; no additional raw cancellation counter or event trace was supplied. Together with CAP-PHONE-015, this completes the requested finite phone functional checklist as owner-reported evidence. Revision-linked closeout review/checkpoint remains separate, with no new tag or push.

Coordinator checks the unchanged Start/reset/cancel paths and passes all eleven existing CaptureStateTests, including cancellation/stale authorization and reset-before-consent/late-sample rejection. This is host state coverage, not a repeat of physical consent. No implementation/reinstall, recording, image/credential/location collection or personal-settings change is needed. [Gate 3 readiness](verification/GATE_3_READINESS.md) distinguishes finite phone evidence from formal checkpoint and later sustained/TFT work.

Source provenance follow-up: asked whether the Mac receiver ran from `/Users/sjc/Documents/Projects/cfmoto-ios` and the last phone install after the higher-resolution update used that folder's Xcode project, the owner confirms both came from that primary project. Public executable source is unchanged from approved aggregate `016a3c3`; phone source has not changed since `7b404a7`. This supplies owner-confirmed execution/build-path provenance linked to the controlled handoffs, not an independently measured installed-binary SHA. No repeat of accepted functional cases is required to obtain counts.

### EC-PHONE-001: Synthetic EasyConnect Pattern PASS

Owner reports on 2026-10-06 after the new Dashboard Simulator phone-test handoff:

```json
{"event": "listening", "mode": "synthetic-no-crypto"}
{"channels": 4, "decoded_frames": 12, "keyframes": [0, 6], "mode": "synthetic-no-crypto", "pull_only": true, "result": "PASS", "video_frames": 12}
```

| Item | Observation / evidence boundary |
| --- | --- |
| Phone terminal result | Owner: Session Completed; Profile Synthetic identity; Pattern frames 12; Pattern keyframes 2 |
| Mac result | Owner-reported PASS; four channels, twelve video/decoded frames, keyframes at zero-based indices 0 and 6, pull-only synthetic-no-crypto mode |
| Interpretation | The documented simulator's PASS checks independent decode, geometry, calibration colors, marker movement and ordered keyframe restart. This is source interpretation, not agent-observed transport or owner-reported visual inspection |
| Device / provenance | Previously reported iPhone 17 Pro / iOS 27.0.1. Handoff targeted primary `b4afb68290e10ddd120c2b5620b012f9978a2289` and approved source `05354e008ba97721da84be17547a42310b15456a`; exact executed/installed revisions were not separately confirmed |
| Network / permissions | Successful phone-to-Mac exchange is supported; actual addresses/interface path, Local Network prompt and firewall setup were not separately supplied. The intended physical configuration is explicit private IPv4 with Wi-Fi-scoped transport |
| Lifetime / lifecycle | Duration, error row, post-completion counter stability, early Stop, background termination and a fresh manually started session were not separately reported for this profile |
| Privacy / motorcycle | Generated pattern only, invented identity and no cryptographic authentication. No real screen pixels, QR credentials, signing values, location or 450NK TFT result supplied |

This is the first owner-reported physical phone-to-Mac synthetic EasyConnect completion, separate from the accepted Gate 3 capture/TLS path. It supports the finite new networking/encoding/decode happy path without production identity, real bike association or TFT acceptance. No implementation change, reinstall or repetition of Gate 3 checks is needed. Do not point this synthetic profile at the motorcycle; real pairing/firmware/topology evidence and reviewed production identity/crypto are required before HELLO-on-TFT testing. Gate 4 remains open; no tag, push or release.

### EC-PHONE-002: Initial Stop, Background And Manual Start Report

Owner reports on 2026-10-06 the following Mac output for both Early Stop and Leaving App:

```text
{"event": "listening", "mode": "synthetic-no-crypto"}
SIMULATOR FAIL: invalid or incomplete synthetic exchange
```

For Manual Start the owner says "Same output as first run no errors". That wording does not distinguish the original successful twelve-frame run from the first interrupted run in this message; do not count it as another PASS or a reproduced restart defect before clarification.

Source inspection confirms the simulator only returns video PASS after receiving and independently validating all twelve frames. Early EOF, connection errors and timeouts share the generic failure line. The app's pattern Stop closes admission then schedules cleanup, and its background hook deliberately stops this synthetic profile. At the initial report, the interrupted exchanges were consistent with deliberate termination but insufficient to prove phone cleanup; final phone fields, stability and the manual restart result needed clarification.

The handoff retained reviewed source `05354e0`, with primary documentation checkpoint `c20a1f6`; exact executed/installed SHA was not supplied. No code change, reinstall, physical re-test or production compatibility claim follows from the generic Mac messages alone. [Lifecycle expectations](EASYCONNECT_SIMULATOR.md#optional-lifecycle-checks) distinguish expected interrupted verifier output from phone terminal checks. Existing CAP-PHONE capture/TLS evidence is separate; no Gate 4 completion, tag or push.

Owner clarification in the same conversation confirms every requested terminal check for both interrupted cases: Session Stopped, counters unchanged for ten seconds, no automatic restart and Start Pattern enabled again on returning. The owner also clarifies that the manual restart produced the original PASS result, with the same final Session/frames/keyframes: Completed / twelve pattern frames / two pattern keyframes, and Mac twelve decoded frames / keyframes 0 and 6. No repeat is requested to recover already supplied observations.

These confirmations complete the requested finite synthetic-profile lifecycle checks as owner-reported evidence: deliberate Stop, background termination with no automatic resumption, restart admission after cleanup and a manually started successful new session. Exact stopped counts, timing beyond the ten-second interval, a directly observed zero counter at fresh Start, permission/error rows and executed/installed SHA were not separately supplied. Do not turn this into a sustained/background-continuity claim: this profile intentionally stops in the background. Production identity/association and actual 450NK TFT acceptance remain unverified; no implementation or reinstall is needed.
