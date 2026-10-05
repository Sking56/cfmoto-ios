# Live Mac capture preview

Gate 3 visual-test preparation, 2026-10-05. This is an opt-in local Mac display for the existing finite TLS receiver, not a recording, TFT connection or completed navigation acceptance. The earlier owner-reported 593-frame PASS / one submission reset / completion-to-Idle remains [separate phone evidence](HARDWARE_INTEGRATION.md#cap-phone-008-receiver-pass-with-google-maps-opened). Actual phone content in this preview has not been inspected.

## Run

The preview changes only Mac tools; the recovery-capable iPhone app does not need reinstalling for this increment. Build the current primary checkout's tools once with `swift build --scratch-path build/SwiftPM`. On an unlocked Mac with a normal desktop session, run in a private interactive Terminal:

```sh
/Users/sjc/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3 Tools/DashSimulator/capture_receiver.py --host <Mac-private-Wi-Fi-IPv4> --inspector build/SwiftPM/debug/VideoInspector --show-code --preview
```

Run from `/Users/sjc/Documents/Projects/cfmoto-ios`, replacing the host placeholder with the Mac's private Wi-Fi IPv4 address. The command uses the verified bundled Python 3.12 runtime; this Mac's default non-login `python3` is 3.9.6. Another Python 3.10+ interpreter is also suitable. Use the same trusted private Wi-Fi network as the phone. `--preview` explicitly allows local display; omit it to retain headless behavior. The temporary code is still shown only through the controlling terminal, never redirected stdout/stderr. Do not share the code. The preview opens only after the phone authenticates, not while waiting for a connection. A brief black initial window can precede the first decoded frame.

Use the phone's LAN Receiver mode, paste the new code, approve fresh Full Display consent, then open Google Maps with the phone unlocked/screen on. Stay stationary. Use a neutral area with no destination and disable notification previews: notifications and other apps can appear on the Mac. Pan and compare the live image with the phone yourself. Report whether map labels are readable, movement changes the image, orientation/color look correct and whether any blank/frozen output appears. Do not send screenshots, recordings, destinations or credentials.

The default run is 30 seconds, bounded to 900 decoded frames; `--seconds` remains 5..60. Resizing preserves the complete decoded 800 x 384 image with black letterboxing, without stretching/cropping or claiming native phone/TFT resolution. The finite test closes/clears the window. Its PASS retains the original counts/geometry JSON; it does not automatically judge visual fidelity or measured FPS. Confirm phone Idle, sharing-indicator termination and stable counters afterwards.

Closing the window or choosing Quit stops this attempt and clears the image. The receiver reports STOPPED with fixed reason `preview_closed`, not PASS, when it observes the inspector's user-stop exit. There is no reconnect or automatic capture restart. During a stalled peer read, disconnect detection can take the existing idle/decode deadline; no deadline is extended. Use fresh receiver credentials/consent for a new attempt. Unexpected decoder/rendering failures also stop and clear the preview.

## Ownership And Privacy

The independent inspector retains its existing parser, geometry/NAL checks and one-decode-acknowledgment-per-pull protocol. The input/decode worker offers one strongly retained validated BGRA pixel buffer into a replaceable locked slot. A main-thread timer consumes only the latest slot; it does not enqueue UI work per frame. AppKit/Core Image hold the current rendered image, not a history. Per-frame autorelease scope, terminal admission, cache/image clearing and process exit bound lifetime. The preview may skip displayed frames under load without changing the independent decoded count.

No network, consent, phone capture/encoder, geometry, credentials or recording capability is added. UI titles contain only the receiver name and geometry. Phone inspector stdout remains counts/geometry only; fixture pixel output cannot be combined with preview. There is no production snapshot/export API. Only tests can export their internally invented buffers for raster QA. The OS or a user can independently take screenshots; this tool does not prevent that.

The implementation uses Apple's [native image view scaling](https://developer.apple.com/documentation/appkit/nsimageview/imagescaling), [Core Image rendering](https://developer.apple.com/documentation/coreimage/cicontext/createcgimage(_:from:)) and [AppKit event loop](https://developer.apple.com/documentation/appkit/nsapplication/run()). Host synthetic rendering/TLS verification is not phone visual acceptance; [exact-source evidence](verification/CAPTURE_LIVE_PREVIEW.md) records that boundary.
