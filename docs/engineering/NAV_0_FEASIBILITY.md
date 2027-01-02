# Can the dashboard stay live while the phone is locked?

**Experiment EXP-NAV-BG-001 passed on the Mac receiver.** The owner authorized a separate [walking test](../../NavigationExperiment/README.md) on `codex/nav-0` alongside Gate 6 testing. The two-minute locked video test passed. This is the first decision in the [post-MVP proposal](../../Post_MVP_Extension.md). Keep the mirroring release separate. No background entitlement or location permission is needed for the current build.

## What changes for the rider

Mirroring shows another app and ends when the phone locks in the owner’s tests. Native navigation would plan a route on the unlocked phone, then draw its own maneuver card for the dashboard. It would not display the contents of Waze, Apple Maps or Google Maps while locked. Test the ability to send changing cards before investing in destination search, directions or map art.

Apple describes real-time navigation as a use for [background location updates](https://developer.apple.com/documentation/corelocation/handling-location-updates-in-the-background). [Background execution limits](https://developer.apple.com/forums/thread/685525) still apply. Location delivery alone tells us nothing about whether the encoder, socket or Wi-Fi path will continue. Never use unrelated background modes to prevent suspension.

## First test with an iPhone and Mac

1. Use a separate experimental build. Start an explicit navigation session in the foreground with informed location permission and a visible Stop action. Use a short walking route and real location updates to drive coarse progress locally. Handle denied or revoked authorization by stopping. Use synthetic turns and distances for the test card. Do not transmit location, destination, route, network identifiers or screen content.
2. On a trusted local network, use a Mac receiver that requests frames like the dashboard. Start with the observed 800 × 400 video profile. Draw a high-contrast turn arrow, simulated distance, a visible monotonic render counter and a machine-readable counter strip. Update the counter **in the pixels** only when a new card is drawn. Aim for 10 updates per second initially. Keep the negotiated stream cadence separate from the draw rate.
3. Feed timestamped buffers into `DashboardFrames.offer` in `OpenCFMoto/Capture/CapturedVideoSession.swift`. Reuse the latest-frame slot, `DashboardVideoEncoder` and EasyConnect pull path. Add an explicit navigation session owner instead of fabricating screen capture consent. Keep the existing mirroring lifecycle, deadlines, network checks and cancellation intact.
4. Prove the Mac can independently decode the marker. Freeze the renderer for 15 seconds while continuing to answer video pulls. Require the receiver to flag a stale picture. Repeated encodes of the same image can increment the transport counters. Also interrupt the socket and check that the report distinguishes a disconnect from frozen imagery.
5. Run an unlocked baseline, then a two-minute locked smoke test without a debugger attached. If the card stays fresh, run for at least 30 continuously locked minutes with the Mac awake, staying in Wi-Fi range. Include stationary and walking intervals. A second person can watch the Mac. Record lock and unlock boundaries independently. No motorcycle is needed.

## Phone to Mac results

Owner-reported runs on iPhone 17 Pro, iOS 27.0.1, with synthetic cards and the Mac receiver. The operator confirmed continuous lock for the full second measurement. The receiver independently checks pixels and cannot attest lock state.

| Measurement | Unlocked baseline | Locked smoke test |
|---|---:|---:|
| Mac decoded span | 29.904 s | 120.028 s |
| Decoded / advances / repeats | 292 / 266 / 25 | 1,164 / 1,058 / 105 |
| Longest gap between advances | 230 ms | 286 ms |
| Phone cards rendered / frames sent | 309 / 292 | 1,304 / 1,261 |
| Location updates / longest gap | 26 / 5.5 s | 73 / 9.0 s |
| Movement | ~20 m | Below detection threshold |
| Peak thermal | Nominal | Nominal |

Both intervals ended with OBSERVED and phone receiver closure. Phone totals include setup before the locked measurement. The difference in frame counts cannot establish packet loss. Location gaps are separate from video gaps. The app reports movement after 10 m of accepted displacement. The following run addressed locked endurance.

## Locked endurance

The operator confirmed continuous lock for the entire interval without intervention, reconnect or manual resume. Peak thermal was nominal. All 60 Mac progress reports and the final OBSERVED record reconciled decoded frames with advances, repeats and one initial frame. The marker advanced between every pair of reports.

| Source | Measurement |
|---|---|
| Mac measurement | 1,800.056 s, 17,354 decoded, 15,869 advances, 1,484 repeats |
| Longest decoded marker gap | 1.243 s, within the 5 s limit |
| Phone session including setup | 18,070 cards rendered, 17,418 frames sent, receiver closed |
| Location | 1,708 updates, longest gap 19.0 s, ~90 m detected |
| Battery | Owner reported no change. Power source and measurement resolution unverified. |

**Pass for synthetic locked projection to the Mac.** The location figures are session totals. Individual fixes cannot be aligned to the lock interval from these aggregates. The 19-second update gap motivates suppressing stale guidance independently of video freshness. The Mac does not certify lock state. No energy savings, live route tracking or motorcycle compatibility are established by this test.

## Evidence and decision

Collect only aggregate counts, elapsed times and device conditions. Record the build, iOS version, phone model, location update count and longest gap, renderer updates, decoded counter advances, repeated or regressing values, longest gap between advances, disconnects, thermal state and battery change. No recordings or raw coordinates. Compare an equal-length unlocked mirroring run at the same resolution, brightness, Wi-Fi conditions and power state before claiming an energy benefit.

| Outcome | Decision |
|---|---|
| At least 30 minutes locked, location progress during movement, advancing decoded markers throughout, no gap above five seconds, no manual resume, no serious or critical thermal event | Proceed to NAV-1 route planning. Verify the real dashboard separately at NAV-4. |
| Updates reach the phone but the Mac sees stale frames or disconnects | Isolate rendering, H.264, suspension and transport with the independent counters. Repeat the failed stage before proceeding. |
| The app is suspended or cannot sustain fresh projection using supported APIs | Record the limitation. Keep unlocked mirroring available and evaluate foreground native navigation separately. |

The five-second freshness threshold is a proposed experiment cutoff, not a navigation safety guarantee. A reconnect or unlock cannot turn a failed interval into a pass. Stop must release location, rendering, video and sockets, including after a failed run.
