# Video pipeline

For the current live display path see [session state](STATE_MACHINE.md), [orientation and source resolution](verification/CAPTURE_SOURCE_RESOLUTION.md) and [physical Waze projection](HARDWARE_INTEGRATION.md#ec-bike-010-first-live-waze-projection). The 800 × 384 Mac fixture and 800 × 400 dashboard negotiation are distinct.

MVP-007/MVP-009, 2026-10-04. REQ-VID-001, REQ-PROJ-005. Gate 2 synthetic implementation is independently approved/verified at 603be12; [evidence and remaining test gaps](verification/GATE_2_HOST.md). Capture and hardware projection remain unimplemented/unverified.

`ScreenFrameSource -> geometry/format conversion -> VideoToolbox H.264 -> Annex-B access unit -> bounded queue -> DATA_NEXT response`

Real and synthetic sources expose the same frame boundary with strong pixel-buffer ownership, increasing presentation timestamps and generation IDs. Add conversion only when delivered geometry/format requires it. The boundary permits later composition; MVP has no compositor, telemetry or audio.

Validate CONFIG_CAPTURE before acknowledging: require all consumed fields, H.264 encoder 2 (wire 0 selects default 2), nonzero dimensions after 16-pixel rounding and a bounded frame rate/geometry policy. Initial host-test policy caps dimensions at 4096 and FPS at 60; these are defensive prototype limits, not 450NK capabilities. The invented 800x386 fixture rounds to 800x384; never label it measured TFT geometry. Actual device support must come from negotiation plus encoder creation/property results.

Initial encoder candidates from the reference are Baseline 3.1, 2.5 Mbps, 30 FPS, one-second IDR and no frame reordering. Negotiate/measure suitability, check every VideoToolbox status and avoid asserting these as target firmware limits. Convert length-prefixed output to Annex-B with bounds-checked NAL lengths and obtain SPS/PPS from the format description. Every startup/recovery keyframe carries SPS/PPS before IDR.

DATA_START clears encoded output and waits for fresh IDR. DATA_NEXT consumes at most one access unit. Write `[UInt32 LE length][Annex-B bytes]` as one serialized response, without ReqBase 115, token, timestamp or invented trailer. If no unit exists, a bounded wait can expire without a frame response, matching the researched path. Repeated pulls must not create unbounded waiting tasks.

Use bounded encoder in-flight ownership and a small bounded encoded queue. When overload drops predictive output, clear the remaining chain, force IDR and discard dependent frames until recovery; simply dropping the oldest P-frame is insufficient. Stop/generation changes purge all units. Normalize orientation into fixed negotiated geometry when possible; reset/recreate encoding only when the actual encoder geometry/format contract changes.

## Synthetic Implementation

`OpenCFMoto/Video/SyntheticFrameSource.swift` owns an 800x384 BGRA test image with three color bars and a moving marker. `H264Encoder.swift` checks session creation/properties/submission/flush/output and uses Baseline 3.1, 2.5 Mbps, negotiated FPS and no reordering. This is an on-demand, single-in-flight, synchronously flushed prototype, not an asynchronous capture pipeline or a sustained 30 FPS result. Any submission, flush or output failure invalidates the encoder; it cannot resume a possibly broken predictive chain. Deterministic injected-failure tests cover this terminal policy.

`AnnexB.swift` validates 1/2/4-byte length prefixes, NAL bounds and forbidden bits, prepends SPS/PPS to IDR and caps each resulting access unit at 1 MiB. `FrameQueue.swift` defaults to three frames/1 MiB. Count/byte overflow clears the entire predictive chain and waits for a fresh keyframe. Stop/start changes purge output; stale-generation admission is ignored. These queue failure cases are deterministic unit tests, not claims of naturally occurring Network.framework congestion in this on-demand probe.

`Tools/ProtocolHarness/HostProbe.swift` lazily creates the source/encoder after negotiated readiness and DATA_START. Each DATA_NEXT encodes and pulls at most one frame, with no unsolicited raw output. Repeated DATA_START requires an empty media writer, starts a new queue generation and forces IDR. A changed active capture configuration is explicitly rejected. The media writer admits at most four writes/1 MiB plus the four-byte raw header, including in-flight output. The test exits only after twelve writes drain; it is not a production session/Stop watchdog.

The Python dashboard collects at most twelve bounded raw units in memory and invokes `Tools/VideoInspector/Inspector.swift` in a separate process. That executable has no encoder/core dependency and independently parses framing/NALs, constructs the decoding format and decodes through VideoToolbox. Checks require dimensions, RGB samples, marker movement, Baseline 3.1 and startup/restart SPS/PPS/IDR. Both ends share Apple's codec engine, so this is independent parser/receiver evidence, not cross-codec or firmware interoperability. No screen/video files are saved by default.

The old framing-only fixture remains non-decodable and is not used as the video proof or HELLO 450NK. Raw-video trailer acceptance, production capture ownership/async backpressure, physical encoder performance, thermal behavior, protected content and 30-minute projection remain open.

## Capture Preview Follow-Up

Gate 3 Mac-only increment, 2026-10-05: explicit `capture_receiver.py --preview` starts the same independent inspector with a native AppKit/Core Image window after authentication. A replaceable decoded-frame slot and main-thread timer preserve bounded ownership; no per-frame UI dispatch queue or recording is added. The default inspector/receiver remain headless with unchanged counts/geometry output. [Run/privacy/stop procedure](CAPTURE_PREVIEW.md) and [exact source verification](verification/CAPTURE_LIVE_PREVIEW.md) remain separate from [owner phone recovery evidence](HARDWARE_INTEGRATION.md#cap-phone-008-receiver-pass-with-google-maps-opened). Actual visual map acceptance is pending.

## Capture Orientation Follow-Up

The owner reports [653 decoded frames, Stopped/Idle, and sideways landscape preview](HARDWARE_INTEGRATION.md#cap-phone-009-live-preview-pass-with-sideways-landscape-content). The follow-up retains each admitted input's ScreenCaptureKit layout, converts its content rectangle from surface points to pixels, crops only metadata-declared padding, applies the native EXIF transform and aspect-fits the reported content over black into 800 x 384 before encoding. It retains the source BGRA/420f format and current encoder across rotations. Absent metadata has documented defaults; present-invalid values are rejected, never silently downgraded to absent. Rendered surfaces have explicit Rec.709 primaries/matrix and sRGB transfer matching the render color space, and native render completion/errors are checked before encoder submission. This is SDR test geometry, not native phone/TFT resolution or HDR support.

The existing single-input serial worker owns a pool capped at two render surfaces, one per-frame autorelease scope and terminal cache/pool release. Encoder invalid-session replacement still has exactly one eligible allowance; rotation does not consume it or restart capture/transport. Independent decoder/parser and TLS/wire format remain unchanged. [Exact-source checks](verification/CAPTURE_ORIENTATION.md) distinguish synthetic rotation/color/ownership tests from pending signed-phone visual acceptance.
