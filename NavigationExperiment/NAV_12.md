# NAV-12 • Continuous dashboard map

Open `Nav12.xcodeproj` and use the Nav12 scheme. This experiment has its own bundle ID. Choose a signing team locally. Earlier installations and their preferences are separate.

## Parked 450NK check

1. Tap **Set up dashboard**, scan the dashboard QR and join or verify Wi-Fi. Allow local network and location access when prompted.
2. Enable **Live maps** and confirm the provider disclosure, or use saved coverage for the current area. Allow position, speed and route sharing, then tap **Start map**. Confirm the map appears with no turn instructions. A first GPS fix and street detail may take time. Cached areas may be missing or expired.
3. Check that the map keeps updating with the phone locked. Unlock while parked. Return to **Planner**, search for a destination and select a route. Tap **Add guidance to dashboard**. Check for a turn banner without another QR scan or connection.
4. End guidance. The ordinary map should return. Try another destination. Arrival should also return to the map. The Mac probe exercises arrival without a road test.
5. Tap **Stop projection**. Check that the dashboard returns to normal and counters stop. Report status and counts only. Keep QR data, locations and destinations private.

Projection defaults to **Until stopped**. Advanced has 1, 5 and 30 minute diagnostics timers. Disconnects and system interruptions can still end projection. Retry once requires the app in the foreground. The bike test can be brief.

## Preferences and data

Rider preferences include miles or kilometers, automatic daylight or fixed colors, automatic rerouting and foreground retry. Live maps remember consent and the selected map data budget. Live requests share approximate areas with OpenFreeMap and can use cellular data. Apple handles search and routing, including optional reroutes. Toll and highway avoidance are preferences, not guarantees.

Home, Work and saved places stay on the device. Recent destinations require opt-in. Clear saved places and history separately. The app keeps QR credentials in memory. iOS may remember joined networks.

## Local validation

From the worktree root, run `swift build --product Nav4Probe` and `swift build --product VideoInspector`, then `python3 Tools/verify_nav4.py --scenario freedrive`. The probe checks one connection through map, guidance, manual return, renewed guidance and automatic return on arrival. Sender state marks the transitions. The receiver checks decoded video continuity. This does not establish phone lock behavior or physical dashboard compatibility.

Use `swift run Nav7Preview --freedrive` with the NAV-7 public sample tile in place for the map-only preview. Append `--day` for daytime colors.
