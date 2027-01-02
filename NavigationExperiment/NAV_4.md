# NAV-4 · Native dashboard experiment

Nav 4 is a separate test app for the 2024 CFMoto 450NK. It streams navigation artwork directly to the TFT using the existing EasyConnect implementation. It does not capture the phone screen. The route line and maneuver are rendered locally. Surrounding streets and rerouting remain outside this experiment.

## Build and test while parked

Follow the [NAV-4F parked checklist](NAV_4F.md) for signing, route setup, the first one-minute unlocked run and the optional locked follow-up. Only the Mac simulation needs an endurance run.

## Behavior and evidence

- **NAV-4A** sends native 800 × 400 artwork in US units with night or daylight colors. The Mac receiver retains its own diagnostic marker.
- **NAV-4B** uses the MVP QR parser, Wi-Fi APIs and dashboard discovery. SSID and service checks cannot prove dashboard identity. Only use a trusted network.
- **NAV-4C** supports one, five and thirty minutes. Optional recovery requires an established stream, a foreground app, a freshly verified network and the same service. It never extends the original deadline. A disconnect while locked requires manual restart.
- **NAV-4D** shows elapsed time, battery change in percentage points when available, sampled peak thermal state, GPS fixes, longest gap and cumulative frame counters across attempts. These are local measurements. Sent counts cannot confirm that the TFT decoded video.
- **NAV-4F** adds session time remaining, handshake progress, start and pull indicators, first-frame timing, encoder resets and failure details. A foreground retry preserves the route progress and the original GPS freshness limit. The app checks the exact Wi-Fi name both before and after discovery.

Share only aggregate counters and observations. Omit QR codes, network names, locations and route images. Physical pairing, lock continuity, recovery and sustained hardware operation still need verification.

## NAV-4E · Mac dashboard simulation

Run from the NAV-4 checkout on a Mac with Xcode selected. This uses synthetic locations, four local EasyConnect channels and an independent VideoToolbox decoder. No motorcycle, iPhone, QR code or Wi-Fi change is needed.

```sh
swift build --product Nav4Probe
swift build --product VideoInspector
python3 -u Tools/verify_nav4.py
```

The default run prints one JSON result per scenario and stops on the first failure. To repeat one case, append `--scenario` with its name.

| Scenario | What the test checks |
| --- | --- |
| live | Night artwork, a changing route and the first simulated turn |
| day | Daylight artwork and progress on the same route |
| gps | Tracking, a 14-second pause in fixes, the location warning and restored guidance |
| disconnect | The simulated dashboard closes the connection after 12 pictures |
| stall | The dashboard keeps answering heartbeats but stops pulling video. The sender must close the session |
| retry | The first connection drops after 12 pictures. One new connection must advance the route. A third attempt is denied |

For a longer run, use one of these commands. Durations from 6 through 1800 seconds are available for live and day. Progress is printed at batch boundaries about once per minute.

```sh
caffeinate -i python3 -u Tools/verify_nav4.py --scenario live --seconds 300
caffeinate -i python3 -u Tools/verify_nav4.py --scenario live --seconds 1800
```

The simulator uses the 450NK split-channel handshake and issues explicit pulls around ten times per second. It repeats media starts and requires fresh parameter sets and an IDR frame. The receiver decodes in bounded batches of up to 40 pictures. It checks the 800 × 400 Baseline stream, rejects the Mac marker strip and samples a 32 × 16 brightness grid in memory. The motion check ignores the footer so a changing clock alone cannot pass. The GPS case intentionally permits the ten-second guidance hold.

The grid detects visual changes and expected features of this synthetic route. It cannot verify every street name or turn. The sender independently checks step progression. Loopback uses the dashboard renderer and retry policy with a synthetic service and a simulated foreground state. It bypasses camera pairing, Wi-Fi association, real GPS, iOS lock behavior and the TFT. No video or location trace is saved. NAV-4F remains a separate hardware test.

### Mac validation record

The five-minute night run decoded 2,984 of 2,984 received frames in 300.005 seconds. The largest interval between received frames was 1,341 ms. The decoder counted 224 keyframes and 2,197 substantial visual changes. The longest stretch without a substantial change was six frames. The harness closed the peer at the scheduled end.

The six-scenario suite also passed after adding the retry case and refining the visual checks. The GPS run decoded 41 warning frames and 52 subsequent tracking frames. The retry case decoded 12 frames before disconnection and 94 after reconnecting.

The 30-minute NAV-4E night run on commit `dd5bbbd` passed. The receiver decoded all 17,993 received frames in 1,800.011 seconds. The largest interval was 371 ms. Across 900 media starts the decoder counted 1,349 keyframes and 13,186 substantial visual changes. The longest stretch without a substantial change was five frames. The receiver ended the session on schedule.

The NAV-4F changes passed a separate run of all six Mac scenarios, including a retry with no new location fixes for the first 1.5 seconds after reconnecting. Both unsigned iPhone and simulator builds passed static analysis. The simulator showed the default one-minute setup with retry off. Physical pairing, dashboard playback and lock continuity remain unverified for Nav4.
