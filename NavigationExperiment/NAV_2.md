# NAV-2 maneuver preview

Run from the root of the NAV-2 checkout on a Mac with Xcode.

```sh
swift test --filter 'NavManeuversTests|NavPlanningTests|PlannerStateTests'
TZ=UTC swift run NavRide build/ride
open build/ride/index.html
```

Use the slider or play at 1×, 4× or 10×. Keep the frames directory next to the HTML file. The simulator produces a 172-sample synthetic ride, a JSON timeline, and separate 800 × 400 PNGs in both themes and unit systems. It includes a stationary interval and checks the maneuver sequence through arrival. The warning examples are separate fault injections. Regenerating replaces files of the same name in the output directory. All examples are fictional.

## Scope and assumptions

- **NAV-2A** projects a fix onto route segments, prefers nearby matches continuous with the previous position and uses cumulative step distances to estimate the next instruction. The first step is departure. Distances are meters and speeds are meters per second. ETA uses current speed when moving and a fraction of planned travel time otherwise. Crossings, close parallel roads and noisy positions can still yield incorrect matches. Off-route and reverse detection are heuristics.
- **NAV-2B** uses English instruction patterns. Unrecognized or localized text retains the provider instruction with an unknown symbol. Roundabout instructions carry exit information in text. No lane guidance or rerouting is inferred.
- **NAV-2C** renders a Core Graphics image with direction, distance, road or instruction, speed, ETA and distance remaining. Call RideSession.receive when a location arrives and poll card(at:) on an independent render clock. The display holds the last guidance for up to ten seconds from the last accepted fix timestamp. It then hides guidance until a fresh usable fix arrives. This experimental threshold is independent of video freshness. The [NAV-0 phone test](../docs/engineering/NAV_0_FEASIBILITY.md#locked-endurance) motivated the 19-second silence test. Wrong-way and off-route warnings also suppress ETA and remaining distance.
- **NAV-2D** runs offline using the NAV-1 route model and simulator. The [Nav2 walking test](NAV_2E.md) links the renderer and tracker to a separate phone app. Real MapKit step semantics, live GPS accuracy and locked projection to the motorcycle require independent validation. Do not use the simulator for travel.

## NAV-2E integration checks

The [phone planning checks](NAV_1.md#phone-validation) and [locked synthetic stream](../docs/engineering/NAV_0_FEASIBILITY.md#locked-endurance) passed separately. After integration, verify the following on the Mac receiver before motorcycle testing.

- [x] Verify fresh video from the physical phone during the initial Mac baseline.
- [ ] Confirm the first card matches the selected alternative and the next instruction in the phone preview.
- [ ] Compare the distance countdown and maneuver transition against real movement on a short walking test within Wi-Fi range.
- [x] Repeat with the phone locked. Verify both location-driven progress and independently decoded frame freshness.
- [ ] Check that a location gap over ten seconds suppresses stale guidance and a fresh valid fix restores it.
- [ ] Confirm Stop and receiver closure release location updates and transmission.

### First physical NAV-2E baseline

The Mac reported OBSERVED over 29.483 seconds with 282 decoded frames, 255 marker advances, 26 repeats and a 417 ms longest gap between advances. The phone reported 27 location fixes, a 4.7 s longest GPS gap, step 3 of 5, 310 rendered cards, 282 sent frames and Idle transport at the end.

Video freshness passed. The owner recognized the maneuver and road, saw distance change with location updates and estimated the displayed maneuver was about half a mile ahead. The original “Current step” row identified the upcoming instruction. This observation does not establish a skipped turn, an accurate route match or the exact distance shown. No gap over five seconds was reported. Locked operation and location shutdown require separate confirmation.

### Locked NAV-2E walking test

**Pass for continuous locked projection and observed distance updates on the original five-second GPS warning build.** The operator confirmed the phone stayed locked without manual intervention or reconnection, the distance changed and the location warning cleared.

| Source | Result |
|---|---|
| Mac locked interval | 120.090 s, 1,177 decoded, 1,079 advances, 97 repeats, 285 ms longest marker gap |
| Phone session including setup | 22 fixes, 11.6 s longest GPS gap, next instruction 3/5, 1,271 rendered, 1,239 sent, transport Idle |

The phone counters include setup before the measured interval. The aggregates cannot time the warning or prove a turn transition. The subsequent ten-second warning change passed simulated boundary and recovery tests. Its physical behavior remains unverified.
