# Using live projection

For the experimental combined app, see [Ride Display](../../NavigationExperiment/NAV_13.md). Choose Navigation for a native map with optional directions or Phone mirror to share the unlocked display. The steps below describe the original mirroring app.

Complete [setup](SETUP_GUIDE.md) first. Keep the motorcycle parked and the iPhone unlocked. On **My bike**, tap **Scan QR**, check the network name and tap **Join Wi-Fi**. **Advanced Pairing** still offers URL import and connection checks. Scanning never joins Wi-Fi and joining never starts sharing.

Tap the gear to open **Settings** while idle. **Connection Details** shows handshake information. **Developer Tools** contains separate capture and pattern tests. Opening a screen starts nothing. Use **Done** to close it. Settings controls are disabled while work is in progress.

## Share your display

1. Leave **Until stopped** selected for normal mirroring. There is no app timer. For a diagnostic run only, open **Settings → Mirroring diagnostics** and select **1 min**, **5 min**, **15 min** or **30 min**. Timing begins with the first queued video frame.
2. In **Settings**, leave **Retry once if disconnected** off for a first check. If enabled, video may resume during the same sharing session. Return home with **Done**.
3. Tap **Mirror Display to Bike**, review the warning and tap **Continue to Screen Sharing**. Choose **Share Entire Screen** in the iOS picker. Cancel to leave sharing off.
4. Watch the active status on home and stay there until your iPhone screen appears on the TFT. Only then switch to Waze. Lock-screen mirroring is unsupported. Rotate the phone and check the map moves and labels remain upright.

## Stop or restart

Use the iOS sharing indicator from any app or return to the home screen and tap **Stop**. Only a timed diagnostic run ends on an app timer. Confirm the indicator disappears and the dashboard returns to normal. Check **Session** for the result. **Completed** is the phone's result. Confirm the display visually as well.

To restart, verify that the bike network is still connected and repeat the sharing steps. Each new session requires consent. After relaunch, scan the QR again if the pairing information is missing. **Forget App Configuration** removes an app-installed Wi-Fi configuration when available. Stop alone leaves the profile in place.

## If startup takes too long

After approving sharing, check the status on home for the current step. If the app responds, tap **Stop** there. Otherwise use the iOS sharing indicator. Once sharing has ended, **Mirroring diagnostics** shows elapsed times from approval to the first complete display frame, connection attempt and first video write. A missing time means the app did not observe that step. The results are lost if you force-quit.

## Recovery and results

The optional retry runs once after a previously streaming connection fails. It allows up to 20 seconds subject to any remaining diagnostic time limit. Recovery checks the network, service and address without rejoining Wi-Fi or renewing consent. Stop to prevent resumption. A new connection after locking or ending capture requires manual sharing.

Open **Settings → Mirroring diagnostics**. After teardown, tap **Export Diagnostics** to preview the read-only JSON in the app. Tap **Done** to close the preview, or explicitly choose **Share JSON** to open the iOS share sheet. Nothing is shared automatically. **Clear Diagnostics** removes the in-memory report, and the next mirror attempt also replaces it. Clearing cannot remove external copies. See [Testing](TESTING_GUIDE.md) for separate checks.
