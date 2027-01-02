# NAV-4F · Parked dashboard test

Use a stationary bike and keep each run short. Skip testing if the battery is low. Stop if the display behaves unexpectedly or either device overheats. The 30-minute endurance test runs on the Mac and needs no bike.

## Prepare the route

1. Open [Nav4.xcodeproj](Nav4.xcodeproj) in Xcode. Select **Nav4**, choose your signing team and use a unique bundle identifier if needed. Check that the profile supports **Hotspot Configuration** and **Access WiFi Information**. Install on the iPhone, stop the debugger and open Nav4 from the Home Screen.
2. While you have internet access, select **Live**, allow location access while using the app, choose a public destination and select a route. Tap **Send route to bike**. The app keeps this route in memory while you switch networks.
3. In **Bike projection**, tap **Scan QR**, allow camera access and scan your dashboard. Tap **Join Wi-Fi** if needed. A connection without internet is expected. Only use a trusted dashboard. iOS may remember the network.

## First run · Unlocked

- [ ] Choose **1 min** and leave **Retry once while app is open** off. Review **Share my route, position and speed with this dashboard** and enable it when ready.
- [ ] Tap **Verify and start projection**. Allow Local Network access. Keep Nav4 open. A fresh join can take five seconds to settle, followed by up to 20 seconds for verification. **Stop pairing** cancels verification.
- [ ] Watch **Time left**. The minute begins after verification and includes connection setup. Check for **Streaming live ride** and increasing **Frames sent**.
- [ ] Check the bike display directly. Look for an upright, legible 800 × 400 route line and guidance without a test strip. Surrounding street tiles and automatic rerouting are outside this test. The phone preview refreshes more slowly.
- [ ] At timeout, look for **Test finished**, the bike display returning to normal, the location indicator clearing and the counters stopping. Scroll to **Ride diagnostics** before closing the sheet. Sent frames alone cannot confirm dashboard playback.

## Follow-up runs

After a successful unlocked test, start another one-minute session. Lock the phone **after** video appears. Note how long the phone stays locked and whether the dashboard keeps updating until timeout. A warning can replace guidance after ten seconds without a fresh location. Note whether it clears when fixes resume.

If useful, try **Stop projection** during a separate short run and check that the dashboard and phone both stop. To check recovery, enable **Retry once while app is open** and keep Nav4 in the foreground. If the connection drops, the app can retry once on the same verified dashboard within the original timer. A disconnect while locked requires a manual restart.

## What to report

- Unlocked or locked, approximate lock interval, image orientation and legibility, any freeze or warning, and whether the dashboard returned to normal.
- Session status, elapsed time, battery change, peak thermal state, GPS fixes, longest GPS gap, frames rendered and sent, and retries.
- If video fails, include dashboard phase, wake accepted, handshake, video started, video requested, first frame time if shown, encoder resets, and any failure phase and message.

Omit QR codes, network names, locations, destinations and route images. Mark anything you could not observe as untested.
