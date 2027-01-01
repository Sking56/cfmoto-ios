# Pairing and Wi-Fi probe

## Home and Settings

On **My bike**, scan the QR, confirm the network name and join explicitly. Neither step starts mirroring. **Advanced Pairing** retains URL import and connection checks. Tap **Mirror Display to Bike** and approve sharing for each new session. Watch active status on home and use **Stop** to end sharing. Keep the phone unlocked.

| Control | UI test identifier | Expected behavior |
|---|---|---|
| Settings gear | `openSettings` | Opens **Settings**. Settings controls are disabled during work. |
| Retry once if disconnected | `mirrorRecovery` | Opts into a single retry during existing consent. |
| Diagnostics | `openDiagnostics` | Opens **Mirroring diagnostics**. |
| Duration picker | `mirrorDuration` | Defaults to **Until stopped**. Diagnostic presets are **1 min**, **5 min**, **15 min** and **30 min**. |
| Developer Tools | `openDeveloperTools` | Opens separate test controls. |
| Connection Details | `openConnectionDetails` | Shows handshake information. |
| Done | `closeWorkspace` | Closes the workspace. |

`MirrorDuration.manual` has raw value `0` and schedules no app timer. Stop, system interruption and failure can still end sharing. Lock-screen mirroring is unsupported.

## Gate 6 post-consent startup

The [five-minute test](HARDWARE_INTEGRATION.md#ec-bike-013-five-minute-projection-and-first-connection-delay) narrowed the remaining freeze to the interval between approval and visible video. The app now keeps the picker on the main actor and submits stream creation, output registration, start and teardown to a dedicated serial queue. The capture deadline starts before the worker constructs the stream. The queue change addresses one possible cause. It has not been validated on the phone.

The mirror report adds three optional elapsed times in milliseconds. They share the same origin, when the app accepts a valid picker selection. Time spent deciding in the picker is excluded. An absent field means the milestone was not observed.

| JSON field | First milestone |
|---|---|
| `consentToDisplayMS` | The app observes a complete frame in the display mailbox. The check runs approximately every 50 ms. |
| `consentToTransportMS` | Wi-Fi checks, any join wait, discovery and SSID confirmation have finished. The app is about to start the first dashboard transport. |
| `consentToVideoWriteMS` | Network.framework reports the first completed video write. Rendering on the TFT is a separate observation. |

The report retains the first values across a retry and resets on a new manual start. No clock timestamps, Wi-Fi identifiers, addresses or screen content are included. **Time to wake reply** and **Time to first frame** in the dashboard section still use the start of the current transport as their origin.

## Gate 6 diagnostics and recovery

**Retry once if disconnected** is off at launch. It applies only to a live mirror with at least one successful video write. A connection or send failure can start one recovery attempt. The two-second heartbeat also checks for ten seconds without newly queued video. Protocol errors, permission loss, explicit Stop, invalid capture and initial setup failures do not trigger recovery.

The owner invalidates callbacks from the old transport, waits one second, rechecks the exact SSID, repeats discovery, checks the SSID again and requires the original service endpoint and IPv4 peer. An unknown SSID can be polled. A different SSID ends the attempt. Recovery never applies Wi-Fi credentials. The service and address remain in memory only during sharing. Those checks do not authenticate the receiver. A new encoder starts with a keyframe. The first completed video write on the replacement transport counts as recovery. The attempt is limited to 20 seconds. A timed diagnostic run retains its original deadline, which can shorten the attempt. Stop, loss of capture, timeout or another transport failure ends recovery. A manual restart requires new consent.

**Mirroring diagnostics** aggregates both transports. Dashboard test rows describe the current transport. Capture time begins at the first accepted complete frame and includes setup and interruptions. Rates are cumulative averages over this interval and display zero for the first second. Capture FPS counts accepted frames. Replaced frames were superseded before the encoder read them. Dashboard pulls may repeat static images. Encoded frames count video units queued. Sent frames and bitrate count completed network writes and H.264 payload bytes, excluding headers. Neither count proves TFT rendering. Queue depth includes in-flight control and video writes. Peak depth is the largest aggregate across channels. Thermal levels are sampled during transport updates, roughly once a second while streaming. Short peaks may be missed.

Once capture and networking settle, **Export Diagnostics** opens a read-only preview of the report JSON. **Done** closes it. **Share JSON** opens the iOS share sheet only on request. **Clear Diagnostics** removes the latest in-memory report without affecting external copies. Schema version 1 includes up to 26 original allowed fields and `schemaVersion`. Absent optional fields are omitted. The report contains no absolute timestamps or private payloads and is retained until cleared, replaced or the process exits. [Parked device checks](../product/TESTING_GUIDE.md#parked-checks) remain required.

## Gate 6 fresh join check

With the 450NK parked and MotoPlay open, tap **Scan QR** on home. Leave the address empty. For this timed check, select **1 min** in **Settings → Mirroring diagnostics** and return home before joining. A few seconds of moving video are enough for the startup check. Record **Media starts**, then stop. Use **Join Wi-Fi** when disconnected. As soon as the app confirms Wi-Fi, tap **Mirror Display to Bike**, then **Continue to Screen Sharing** and **Share Entire Screen**. Stay in the app until the screen appears on the TFT. Switch to Waze and keep the phone unlocked. Locking ended sharing in the owner's Gate 5 test.

For timed diagnostics, the choice stays in memory for retries and locks during setup and streaming. Timing starts with the first queued video frame. Pending writes have up to five additional seconds to finish. Stop and system stop remain available. The HELLO pattern stays at ten seconds.

For a timed run, check that Waze is still updating periodically and just before the end. Note any freezes, disconnects or thermal warnings. At completion verify the sharing indicator goes away and the TFT returns to normal. Record Session, Handshake, Video span, Display frames and errors. **Video span** measures the time between the first and last frames queued on the phone, rounded down to whole seconds. A 30-minute run can show 29:59. A completed timer alone does not confirm continuous video.

After an in-app join succeeds, the app allows a five-second window for the network to settle. Association checks and picker time count toward it. Only the remaining time is spent waiting, with Stop available. A join reporting an existing association adds no wait. The app rechecks the paired network after waiting. This interval is a trial mitigation for [EC-BIKE-011](HARDWARE_INTEGRATION.md#ec-bike-011-gate-5-live-lifecycle-confirmation). Wi-Fi readiness and the cause of the deadline remain unverified.

Record **Time to wake reply** and **Time to first frame**. Both are cumulative milliseconds from the start of EasyConnect listener setup after discovery. The first frame is counted when queued for transmission. It does not measure TFT display latency. If a timeout occurs, note the stage, handshake count, elapsed time and whether scrolling still worked. Record the result before starting another attempt. Retry manually while still connected and compare. No credentials, network identifiers or screenshots are needed.

## Gate 5 parked display test

Use only your own parked motorcycle and its Wi-Fi. The dashboard protocol does not authenticate the receiver or encrypt the video stream. Other apps and notifications can appear on the TFT. Silence notifications and close sensitive apps before sharing. No audio is sent and the app saves no recording.

1. Build and run on the iPhone from Xcode. Open MotoPlay and use **Scan QR** on home. Choose **1 min** in **Settings → Mirroring diagnostics** for this check. Return home and tap **Join Wi-Fi** if needed. Use **Verify Current Wi-Fi** in **Advanced Pairing**, then tap **Done**. No Mac receiver is needed.
2. Tap **Mirror Display to Bike**, read the inline warning and tap **Continue to Screen Sharing**. Check that the iOS prompt appears without switching apps. Cancel once and verify no dashboard session starts. Repeat and choose **Share Entire Screen** in iOS. Stay on home until the TFT shows the phone screen. Leaving during setup cancels the attempt.
3. Switch to Waze with the phone unlocked. Pan the map and rotate both ways. Look for movement, upright labels and readable detail. On the tested 450NK the expected negotiated output is 800 × 400. Portrait content will have side bars.
4. With the one-minute diagnostic preset, check that sharing ends and the TFT returns to normal after about 60 seconds from the first video frame. Check Capture, Session, Handshake, Video, Display frames and any error. Report only those values and observations. Omit QR, network details and screen images.
5. Repeat with an early system stop, then a manual restart and in-app Stop. Check the indicator disappears, frame counts stay fixed for ten seconds and no stream restarts on its own.

The app waits for a complete frame before checking Wi-Fi and discovering the dashboard. It keeps the latest input, normalizes orientation and crops capture padding before fitting to the negotiated size. Each dashboard pull requests one H.264 frame. A static screen may repeat. Only an established live session may continue while another app is foreground. See the [first Waze run](HARDWARE_INTEGRATION.md#ec-bike-010-first-live-waze-projection) for physical results.

## HELLO 450NK dashboard test

1. Park the bike, open MotoPlay and run the updated OpenCFMoto app on the iPhone. Use **Scan QR** on home if needed. Keep the manual address empty.
2. If already connected, skip Join. In **Advanced Pairing**, use **Verify Current Wi-Fi** to check the network. Only continue on your own dashboard network. No Mac receiver or screen sharing is needed.
3. Return home and open **Settings → Developer Tools**. Tap **Start HELLO 450NK** once and keep this page open. Each attempt checks the SSID before and after Bonjour discovery. Once all three listeners are ready, the app opens the advertised service directly for wake. Before sending, it verifies a private IPv4 peer on Wi-Fi and restricts callbacks to that address. **Find Dashboard** alone still sends no commands.
4. Look for HELLO 450NK, color bars and a moving white marker. Check that the normal display returns after the test. Stop, leaving this page or backgrounding the app ends the test. Wi-Fi configuration remains in place.
5. Record Check, Session, Listeners ready, Wake progress, Wake reply bytes, Wake accepted, Handshake, Last command, Video, Pattern frames, Keyframes, error and what appeared on the TFT. Omit the QR, network details, serials and keys. Completed means the phone finished sending. Only visual confirmation establishes display success.

The foreground session uses the [legacy client profile](LEGACY_IDENTITY.md) with Android compatibility fields, generic Apple/iPhone metadata, OS major version and a new temporary key and UUID per attempt. It does not authenticate the service. Only the discovered peer is accepted on Wi-Fi callbacks. A 30-second deadline starts before listener setup. The pattern runs for ten seconds from the first encoded frame. Video is H.264 Baseline 3.1, bounded to 320–1280 by 160–720 aligned pixels within the encoder throughput limit. Screen capture stays separate.

## No Router entry

[Owner result](HARDWARE_INTEGRATION.md#wifi-phone-002-easyconnect-endpoint-reached) for the 450NK is Endpoint check passed. A manual router address was unnecessary. This finite check closes the connection, so the next protocol session must rediscover the service.

The owner verified the QR network and reported an empty Router field. With MotoPlay active and the phone connected, import the QR, leave the address blank and tap **Find Dashboard**. Allow Local Network access if prompted. The app verifies the exact SSID, browses only the local [EasyConnect service](https://github.com/zanderp/open-cfmoto/blob/0abbe2a70119d6dd46ac6b8a0715ff267fcdb316/app/src/main/java/dev/zanderp/opencfmoto/EasyConnDiscovery.kt) on Wi-Fi for up to 12 seconds, and uses the first nonempty result set. Multiple simultaneous results fail. A single result gets a 10-second TCP check using its advertised port, followed by a second SSID check. No hotspot apply, guessed gateway, port sweep, wake message or video is involved. The endpoint is unauthenticated. A timeout only establishes that no usable advertisement arrived during the check. Record Check and sanitized error only.

This hardware branch adds the single Bonjour declaration and discovery action to the earlier manual-only version documented below.

## Checking an existing connection

The owner reported an unresponsive app during Join and an iOS connection with no internet. The cause and exact SSID remain unconfirmed. Keep the phone attached by USB for debugging while changing networks. After installing the updated build, scan locally and choose **Verify Current Wi-Fi** if Settings shows the motorcycle network selected. This reads the current SSID for up to 30 seconds without applying a profile or opening TCP. Verification alone cannot confirm ownership of a saved configuration. If iOS cannot return the SSID, this check may time out even when connected.

The elapsed timer runs during an active operation. If the app freezes again, note the Check stage and elapsed time. With Xcode attached, pause the process and inspect the main thread. Keep credentials and debugger variable values private. The system join callback can remain outstanding after Stop and the 90-second reporting threshold. The app blocks overlapping operations until the callback settles.

## Verify Wi-Fi before the endpoint

The owner confirmed that the imported QR network matches the name in Wi-Fi settings. While parked with MotoPlay open, scan the QR in the updated app and compare the full network names again. Leave the dashboard IPv4 field empty. Tap **Join Wi-Fi**, confirm the expected network in the system prompt and keep OpenCFMoto in the foreground. This allows iOS to store the configuration. **Wi-Fi verified** records a matching network at that instant and ends the check without opening a TCP socket. Record the Check and App Wi-Fi configuration rows and any sanitized error. Keep names, credentials and addresses private.

Once verified, check whether the network details in Settings show a Router entry. Its presence alone cannot identify the dashboard. A valid private address changes the action to **Join & Check** for a separate endpoint test. The app never adds or removes a DIRECT prefix.

## 450NK authentication follow-up

On `codex/450nk-hardware-integration`, scan again after installing the updated build. If import fails with unsupported authentication, report only the **QR authentication** row. It shows a fixed label, a canonical decimal code from 0 through 255, extra whitespace or the byte count of an unknown value. Keep QR images, URLs, network identifiers and passwords private. A successful import should show Ordinary AP, WPA personal and Idle. Leave Join & Check alone until the dashboard endpoint is known.

The 2024 450NK owner reported the diagnostic label WPA with unsupported authentication. The diagnostic uppercases labels, so the original case is unknown. The hardware branch treats WPA as a candidate for the existing WPA personal join, subject to the same AP, SSID and printable ASCII passphrase checks. The label alone cannot confirm the negotiated security or actual association. Explicit WPA or WPA2 PSK spellings with an underscore, space or no separator also work. Bare WPA2, numeric values, enterprise and unknown modes remain unsupported. The original acceptance record below describes the earlier build.

Reviewed source `84d3e74876f99a2ec31e44054e0f1ecdf7becd3c` is integrated into primary local `main` at `4fb9bb2cd56476c7f7afe3e420c417cb4311f1c3`, with original private signing/formatting retained. [Review and integration](verification/PAIRING_WIFI.md#local-integration) record exact checks and the external UI-state preservation exception. This is not signed-capability/radio/TFT acceptance; the first phone check below is still pending.

2026-10-06 candidate on `codex/pairing-wifi`, based on primary `86a7812`. This is a foreground, opt-in ordinary-AP setup and zero-payload TCP probe, not a bike handshake, pairing trust establishment, projection session or hardware compatibility claim. [Networking research](NETWORKING.md) and the pinned [QR source](https://github.com/zanderp/open-cfmoto/blob/0abbe2a70119d6dd46ac6b8a0715ff267fcdb316/app/src/main/java/dev/zanderp/opencfmoto/QrData.kt) are the references. Independently authored Swift; no Android dependency or copied source.

## Implemented boundary

- Secure local URL entry/import or explicit QR-only camera scanning. Import parses locally; it never opens/fetches the URL. The entry is cleared after Import, on leaving the view and on background. Only the selected pairing plan remains in volatile app memory for a manual retry. OpenCFMoto does not persist the QR/plan in its own preferences, keychain, logs or a remote service. Applying the persistent configuration explicitly authorizes iOS to store the network credentials in its Wi-Fi configuration/keychain; app-memory-only handling is not a claim that system storage is absent. Clear releases the app plan; no guaranteed secure-memory erasure is claimed. System keyboard/clipboard/camera behavior is outside that application guarantee.
- Classic QR parser remains unchanged. The new import boundary rejects decoded SSID bytes that this parser would trim; it never joins the altered name. Structured percent-encoded query items retain form `+` versus literal `%2B` handling and the parser's last-SSID selection. Internal whitespace and literal plus signs remain exact. A separate join policy requires an AP advertisement (action bit 0 or 1), explicit `wpa-psk`/`wpa2-psk`, and an exact ASCII WPA personal passphrase of 8..63 characters, matching the [native initializer's documented limit](https://developer.apple.com/documentation/networkextension/nehotspotconfiguration/init%28ssid%3Apassphrase%3Aiswep%3A%29-3ll1v). Raw 64-character hex keys are rejected, not silently transformed. No trimming of passphrases. AP+P2P advertisements such as action 9 select only the advertised ordinary AP; this does not implement P2P negotiation. Missing/unknown modes, P2P-only, phone-hosted-hotspot, open/WEP/enterprise/WPA3-only authentication and missing authentication fail closed. These conservative candidate limits may need revision from actual TFT evidence.
- The endpoint must be explicitly entered, canonical RFC1918 IPv4 with a nonzero/non-255 last octet. No guessed gateway, hostname resolution, Bonjour advertisement, scan, broadcast or multicast. TCP port 10930 is the pinned EasyConnect wake port, but **no wake or other protocol bytes are sent**. A service on this port is not authenticated or identified as a dashboard.
- Xcode requests only Hotspot Configuration and Access WiFi Information entitlements. Camera permission is requested only by Scan; capture never requests it. No location/microphone, VPN/provider or Hotspot Helper capability. Actual signing-profile authorization must be verified on installation; unsigned compilation is not entitlement authorization. The simulator explicitly disables hotspot joining and does not stand in for radio/privacy acceptance.
- An explicit Join & Check applies a persistent (`joinOnce = false`) exact-SSID WPA personal configuration, separately verifies current SSID with `fetchCurrent`, then attempts a Wi-Fi-required TCP connection. Nil apply error, configured profile, matching SSID and endpoint reachability are distinct evidence. Unavailable SSID information never falls back to claiming association. Apple documents that successful [apply](https://developer.apple.com/documentation/networkextension/nehotspotconfigurationmanager/apply%28_%3Acompletionhandler%3A%29) does not prove association or TCP readiness. [joinOnce](https://developer.apple.com/documentation/networkextension/nehotspotconfiguration/joinonce) conflicts with switching to navigation apps beyond its foreground lifetime.
- Endpoint success closes the probe socket and means only "Endpoint check passed" at that instant. It is not continuous health, authenticated pairing, capture execution/background continuity, Internet access for Maps/Waze or TFT display acceptance.

## Attempt ownership and cleanup

One MainActor owner serializes setup and holds admission across the system apply callback. Configuration-query deadline is five seconds; system-apply reporting threshold is ninety seconds; association window is thirty seconds with one-second queries; endpoint deadline is ten seconds. Endpoint success requires a second matching-SSID check within five seconds, so a network change during connection cannot pass from the earlier SSID observation alone. These are candidate probe budgets, not measured motorcycle timings. There is no automatic retry or automatic rejoin.

The system apply operation has no cancellation API. Stop/background/view exit suppresses all subsequent work and reports Waiting for system join result until its callback arrives. The ninety-second threshold likewise suppresses follow-on work but **does not release apply admission**. A late success can still have joined/installed a profile; that app-owned profile is retained and becomes explicitly forgettable after the callback settles. Never promise that Stop cancelled the system alert or restored the previous network. If a callback never arrives, the app cannot safely start another apply in that process; Settings/system resolution or relaunch is required, with persistent profile behavior acknowledged.

Non-apply query/socket completions and timers are generation/stage guarded. Stop takes precedence over late success; returning to the foreground never restarts work. The setup probe deliberately terminates when backgrounded. A persistent Wi-Fi profile is not background execution authorization. This increment does **not** test or implement a background bike session.

An explicit system `pending` error rejects this apply request and is distinct from this model's unresolved own callback. It reports another system request is pending, with no automatic retry; a later user-initiated retry is possible after system resolution. Only the unresolved owned callback holds admission indefinitely.

Stop retains the persistent app configuration. Forget rechecks the exact SSID against `getConfiguredSSIDs`, removes only that app-owned configuration, then checks that the configuration is absent. The API has no removal completion, so absence is not confirmation of radio disassociation or previous-network restoration. Unconfirmed removal retains ownership and presents a manual retry/Settings state. A manually joined `alreadyAssociated` network without app ownership cannot be forgotten by this model. Replacement import is blocked while an owned profile remains; resolve it before selecting a different pairing plan.

The endpoint probe runs separately from the pattern and live display tests. Only explicit display sharing connects screen capture to the bike.

## First phone check without the bike QR

After reviewed integration, open the primary `/Users/sjc/Documents/Projects/cfmoto-ios/OpenCFMoto.xcodeproj`, select the existing OpenCFMoto scheme and your iPhone, and build/run using your retained signing settings. The signed profile must authorize Hotspot Configuration and Access WiFi Information. If Xcode reports unsupported capabilities/provisioning, stop and report only the sanitized error; do not remove entitlements to make a build appear successful. Profile capabilities depend on [Apple program membership](https://developer.apple.com/help/account/reference/supported-capabilities-ios/). Signing authorization has not been tested by the unsigned host builds.

Open **Advanced Pairing** and enter this invented fixture locally:

```text
https://pairing.example.invalid/?ssid=SYNTHETIC-AP&pwd=fixture-only-0001&auth=wpa2-psk&action=9
```

Tap Import. Expected: Network SYNTHETIC-AP, Mode Ordinary AP, Security WPA personal, Check Idle; no automatic Wi-Fi join or endpoint connection. Do not tap Join & Check for this nonexistent fixture. Clear Pairing should remove it. This only checks signed launch/import/control behavior, not AP association, SSID availability or endpoint reachability. The Scan control may be checked separately with an invented QR; camera consent/denial and background dismissal are still physical acceptance, and no real QR/image needs to be shared or saved.

Only the endpoint check needs a known private address. Keep real credentials and camera content private. Import alone does not test joining.

## Private radio checks, not yet run

Build the primary project only after integration. Verify Xcode's signing profile authorizes both requested entitlements; resolve a provisioning/capability error explicitly, never strip entitlements and claim automatic joining works. The connection flow does not need background capability changes.

Use a parked bike or a controlled WPA2 AP with invented credentials. Obtain TFT firmware version and pairing mode before making a 450NK compatibility claim. Do not paste actual QR, password, SSID, addresses, serial/VIN or navigation content into reports. Record app revision, SDK/OS/device and sanitized states/errors separately.

1. Import a valid local QR; confirm Idle and no automatic network change. Reject P2P-only, missing-authentication and malformed input without joining.
2. Enter the known private endpoint. Join & Check, accept or deny system consent, and distinguish join, matching SSID and TCP results. An absent server must fail/timeout, not pass from association alone.
3. Stop while awaiting consent, during association and during endpoint check. Leave the view/app in each stage; no late callback may open a socket or auto-retry. A pending system result retains admission until settled.
4. Resolve an app-installed profile through Forget, including delayed/unconfirmed removal. Verify a manually joined profile is not presented as removable and no automatic previous-network restoration is promised.
5. Relaunch/force quit with a persistent profile and verify its actual behavior in Settings. No app-persisted QR/credential restoration exists. Switch to Maps/Waze and lock separately; no background TCP/session claim is made by this foreground probe.

The [Gate 4 hardware record](HARDWARE_INTEGRATION.md#ec-bike-009-gate-4-lifecycle-confirmation) covers HELLO and restoration. [Verification](verification/PAIRING_WIFI.md) records exact host/native/review evidence and limitations.
