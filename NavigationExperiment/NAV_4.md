# NAV-4 · Native dashboard experiment

Nav 4 is a separate test app for the 2024 CFMoto 450NK. It streams navigation artwork directly to the TFT using the existing EasyConnect implementation. It does not capture the phone screen. The route line and maneuver are rendered locally. Surrounding streets and rerouting remain outside this experiment.

## Build and test while parked

1. Open [Nav4.xcodeproj](Nav4.xcodeproj). Select Nav4, choose a signing team and a unique bundle identifier if needed. The provisioning profile must support Hotspot Configuration and Access WiFi Information. Background location is enabled. Install on the iPhone and launch without the debugger.
2. With internet access, choose **Live**, search for a public destination and select a route. Tap **Send route to bike**. This retains the chosen route while Wi-Fi changes. The button opens setup without transmitting video.
3. Scan the dashboard QR and grant camera access. **Join Wi-Fi** requests the system connection. If already connected, skip joining. The app keeps pairing details in memory while the sheet is open. iOS may save the network. The bike network may have no internet.
4. Start with **1 min**, retry off. Review the sharing toggle. **Verify and start projection** checks the exact network name before and after EasyConnect discovery. Allow local network access. A new join has a five-second settling window. Cancel during verification with **Stop pairing**.
5. Check orientation, legibility, the full image without a test strip, and whether the dashboard returns to normal when the timer expires. The phone preview updates less frequently than the video. Check **Stop projection** separately. Confirm the location indicator clears and counters stay fixed.
6. Only after a successful unlocked run, try a fresh one-minute test. Lock after streaming starts. Observe the TFT and confirm the lock interval manually. A route warning can replace the artwork if GPS goes stale. Verify that the display returns to normal at the end. Longer durations are optional. Avoid draining the motorcycle battery for an endurance test.

## Behavior and evidence

- **NAV-4A** sends native 800 × 400 artwork in US units with night or daylight colors. The Mac receiver retains its own diagnostic marker.
- **NAV-4B** uses the MVP QR parser, Wi-Fi APIs and dashboard discovery. SSID and service checks cannot prove dashboard identity. Only use a trusted network.
- **NAV-4C** supports one, five and thirty minutes. Optional recovery requires an established stream, a foreground app, a freshly verified network and the same service. It never extends the original deadline. A disconnect while locked requires manual restart.
- **NAV-4D** shows elapsed time, battery change in percentage points when available, sampled peak thermal state, GPS fixes, longest gap and cumulative frame counters across attempts. These are local measurements. Sent counts cannot confirm that the TFT decoded video.

Share only aggregate counters and observations. Omit QR codes, network names, locations and route images. Physical pairing, lock continuity, recovery and sustained hardware operation still need verification.
