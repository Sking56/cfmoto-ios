# Capture receiver development probe

Gate 3 preparation. This opt-in test path is separate from EasyConnect, bike identity, pairing and negotiated TFT geometry. It uses the existing 800x384 capture request and 30 FPS encoder candidate, not a measured throughput or firmware capability. No bike QR is needed. The owner reports the first phone-to-Mac decode PASS (227 frames at 800x384) in [CAP-PHONE-005](HARDWARE_INTEGRATION.md#cap-phone-005-lan-receiver-decode); changing map content and complete physical acceptance remain pending.

## Boundary

Default mode remains metadata only. LAN mode requires a manually pasted one-run receiver code and fresh system capture consent. The code identifies a private IPv4 Mac endpoint, its ephemeral TLS certificate SHA-256 fingerprint and a random 128-bit session token. The phone requires Wi-Fi and pins the exact TLS leaf certificate before authenticating. No DNS, cellular fallback, discovery, production identity or automatic reconnect is used. The receiver binds only the explicitly chosen local address. Use a trusted private network; never publish receiver codes or recordings.

The receiver code is `cfmoto-capture-v1://<IPv4>:<port>/<64-hex-certificate-pin>/<32-hex-session-token>`. Only RFC1918 IPv4 endpoints are accepted by the phone UI; loopback is a separate host-test policy. TLS 1.2 or later provides transport encryption. Receiver credentials are ephemeral; certificate/key files are created only in a private temporary directory and deleted after the run.

After TLS: phone sends `CPR1` plus the 16-byte token, receiver verifies it and replies `RDY1`. Receiver sends one `NEXT` per pull. Phone replies with a four-byte little-endian length and one Annex-B access unit; zero length means no unit yet. At the finite test end the receiver sends `STOP`. These commands, empty responses and outbound connection are test-only conventions, not EasyConnect behavior. At most one pull/write is outstanding. Unexpected input, timeout, EOF or Stop terminates the attempt without retrying. Phone idle operations have a ten-second deadline and the complete connection attempt has a 120-second limit.

## Ownership

The sample queue admits at most one strongly owned pixel buffer to a serial encoder worker; no work queue grows per frame. Source throttling uses increasing capture PTS. BGRA and the observed two-plane `420f` format are accepted directly, without synthetic conversion or compositing. Actual dimensions/format must match the encoder configuration. Encoder failures are terminal except for the one eligible invalid-session replacement described below. The bounded encoded queue recovers discarded predictive output only with fresh SPS/PPS/IDR. Network send completion retains capacity until acknowledged by Network.framework; it is not decoder/display acknowledgement.

Stop closes admission before teardown, purges queued media, cancels the connection/deadlines and rejects late callbacks. Encoder teardown runs on its worker, and a new capture cannot start while the prior worker is still owned. System stop/lock cannot trigger automatic capture restart. UI updates are periodic metadata snapshots, not per-frame actor tasks.

The recovery candidate permits at most one native encoder replacement within a still-active capture session, only for `kVTInvalidSessionErr` (`-12903`) from submission, output callback or frame completion. It discards the failed sample and queued prediction chain, disposes of the old encoder, and creates a replacement only on the next fresh admitted sample. The replacement must produce a real SPS/PPS/IDR access unit, preserving generation, input geometry/format and PTS admission. It does not restart capture, reconnect transport, retry the failed sample or extend deadlines. Stop wins; startup/replacement creation, repeated invalidity and every other failure remain terminal. Already-pulled transport packets cannot be retracted and stay ordered before replacement output. Actual phone recovery remains unverified.

## Receiver

The independent VideoInspector has no producer/core dependency. Capture mode parses bounded raw units incrementally and decodes them through VideoToolbox. It checks startup SPS/PPS/IDR ordering and geometry. Default mode remains headless; explicit `--preview` adds a live native Mac window without recording, with [procedure and privacy limits](CAPTURE_PREVIEW.md). A successful count cannot establish Google Maps visual fidelity; manual visual acceptance is separate. Diagnostic output includes counts/geometry only, not image samples, hashes, locations or token values. Only the separate invented NV12 host fixture uses `--fixture` to check changing grayscale samples; never enable it for a phone, and it cannot be combined with preview. A finite frame/session bound and idle deadline prevent indefinite unattended capture. The Mac waits up to 90 seconds for one connection, then runs for 5-60 seconds (30 by default), with at most 900 decoded units.

## Phone test

The reviewed revision is now in the usual primary `main` checkout with your personal signing settings preserved. Reopen `OpenCFMoto.xcodeproj` and reinstall through Xcode on the phone. Do not regenerate the project in this personalized checkout. Keep the phone unlocked and screen on. No bike/QR is needed. Choose a neutral map area with no destination, disable notification previews, and use a trusted Wi-Fi network shared by the phone and Mac. Wi-Fi peer isolation can prevent connection. The first owner-reported decode run passed; follow-up lifecycle and visual-content checks remain pending.

Build the Mac tools in the same checkout:

```sh
swift build --scratch-path build/SwiftPM
python3 Tools/DashSimulator/capture_receiver.py --host <Mac-private-Wi-Fi-IPv4> --inspector build/SwiftPM/debug/VideoInspector --show-code
```

Use Python 3.10+ (including this Mac's bundled Python runtime) and an interactive Terminal with no transcript/recording. Find the Mac's Wi-Fi IPv4 address in System Settings > Wi-Fi > Details > TCP/IP. Explicit `--show-code` displays the temporary code directly in the controlling terminal, not stdout/stderr; it fails closed without that private channel. Paste it into the app's LAN Receiver secure field; do not save/share it. Tap Start Capture, approve Full Display in the system picker, and allow Local Network access when asked. For the recovery candidate, follow the Home-first check below before a separate Google Maps panning run. The Mac's final `PASS` reports decoded count and 800x384 dimensions, not visual inspection or a measured FPS. Receiver completion should end phone sharing. Metadata mode is still the default on a fresh launch.

Repeat with a newly started receiver/new code for system stop-sharing, in-app Stop and lock. Expect the Mac to report `STOPPED` on early peer termination. Confirm phone Idle, counters no longer changing, and no automatic restart. Start a new session only through new capture consent. Do not test while riding. Preserve only counts, dimensions, app/OS revision and observations, never the code or screen content.

### Background-transition diagnosis

The owner reports an immediate encoder stop on leaving OpenCFMoto with Full Display / entire-screen consent; [CAP-PHONE-006](HARDWARE_INTEGRATION.md#cap-phone-006-immediate-encoder-stop-when-leaving-app). This is separate from the foreground decode PASS. The diagnostic revision surfaces `Capture encoder stopped (framework error <number>)` or a fixed category such as `frame dropped`, `invalid frame` or `missing output`. The number is the reported framework status, not an inferred cause. Terminal teardown and fresh-consent requirements are unchanged.

The Mac still prints the original STOPPED line, followed by sanitized JSON with `stage`, `reason`, validated `decoded` count and `elapsed_seconds` measured from the receiver run's start, including connection wait. Stages distinguish waiting/TLS/authentication from media header/body, decoder input/output and finite stop/decoder completion. `peer_stopped` means EOF observed by the Mac, not proof of who initiated it. Never publish the receiver code or an arbitrary exception description.

The next owner report identifies framework status `-12903`, with 110 decodes before peer EOF; [CAP-PHONE-007](HARDWARE_INTEGRATION.md#cap-phone-007-invalid-encoder-session-and-peer-eof). Owner confirms this run failed on returning Home before opening Google Maps. Operation-specific errors now say, for example, `submit error -12903` or `completeFrames error -12903`. LAN Video adds `Encoder resets` (0 or 1) and `Reset operation`; counters remain cumulative within the same capture session. A successful reset is not new capture consent or proof of map content.

The subsequent owner run reports PASS / 593 decoded / 800 x 384 and no failure opening Google Maps; [CAP-PHONE-008](HARDWARE_INTEGRATION.md#cap-phone-008-receiver-pass-with-google-maps-opened). Reset count 1 / operation submit and return to Idle after receiver completion support recovery-path use and terminal handling in this successful finite cross-app run, not visual map acceptance or general reliability. Native live preview is the next implementation step; use a fresh receiver/code and Full Display consent for a separate stationary Maps panning/visual check afterwards, unlocked/screen on, reporting the result, final metadata and sharing-indicator termination. If it fails, also report complete/encoded/sent counts, format/dimensions and detailed red error. No sustained/locked operation or general background reliability is claimed; do not add audio/background-task workarounds from this result.

## Acceptance

Before integration, close the two Gate 2 gaps: batched pulls with held send completion/teardown, and explicit startup/restart NAL wire order. Test source format validation, NV12 decode, admission bounds, slow encoder/send, stale generations, stop and failure cleanup. Independently review the exact committed source and verify clean host/native checks. Preserve owner-local signing settings rather than committing them.

Actual signed-phone TLS/local-network consent, transmitted map decode/content, lock/system-stop disconnect, reconnect through fresh consent and navigation background delivery must be recorded separately. No Gate 3 tag is justified by host fixtures or unsigned builds.
