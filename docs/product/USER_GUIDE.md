# Using live projection

Complete [setup](SETUP_GUIDE.md) first. Keep the motorcycle parked. **Start Capture** and **Start Pattern** are separate tests in **Developer Tools**. For the bike, use **Scan QR** and **Join Wi-Fi** on home, then select the session duration. **Advanced Pairing** provides additional setup controls.

Home shows the connection status and 450NK controls. **Connection Details** opens the raw handshake information for troubleshooting. Opening it or **Diagnostics** does not start a connection or sharing.

## Share your display

1. Under **Live display**, choose **1 min**, **5 min**, **15 min** or **30 min**. Start with one minute. The timer begins with the first queued video frame.
2. Leave **Retry once if disconnected** off for a first check. If enabled, a dropped connection may resume automatically while sharing remains active. See the recovery limits below.
3. Tap **Mirror Display to Bike**, review the warning and tap **Continue to Screen Sharing**. Choose **Share Entire Screen** in the iOS picker. Cancel to leave sharing off.
4. Stay on this page until your iPhone screen appears on the TFT. Only then switch to Waze. Keep the phone unlocked. Rotate the phone and check the map moves and labels remain upright.

## Stop or restart

Use the iOS sharing indicator from any app or return to the home screen and tap **Stop**. Letting the timer finish should also end sharing. Confirm the indicator disappears and the dashboard returns to normal. Check **Session** for the result. **Completed** is the phone's result. Confirm the display visually as well.

To restart, verify that the bike network is still connected and repeat the sharing steps. Each new session requires consent. After relaunch, scan the QR again if the pairing information is missing. **Forget App Configuration** removes an app-installed Wi-Fi configuration when available. Stop alone leaves the profile in place.

## If startup takes too long

After approving sharing, look under **Live display** for the current step. If the app responds, tap **Stop** there. Otherwise use the iOS sharing indicator. Once sharing has ended, **Mirroring diagnostics** shows elapsed times from approval to the first complete display frame, connection attempt and first video write. A missing time means the app did not observe that step. The results are lost if you force-quit.

## Recovery and results

The optional retry runs once after a previously streaming connection fails. It allows up to 20 seconds within the original duration. Recovery checks the network, service and address without rejoining Wi-Fi or renewing consent. Stop to prevent resumption. A new connection after locking or ending capture requires manual sharing.

Open **Diagnostics** from home to see **Mirroring diagnostics**. After teardown, tap **Export Diagnostics** to preview the read-only JSON in the app. Tap **Done** to close the preview, or explicitly choose **Share JSON** to open the iOS share sheet. Nothing is shared automatically. **Clear Diagnostics** removes the in-memory report, and the next mirror attempt also replaces it. Clearing cannot remove external copies. See [Testing](TESTING_GUIDE.md) for separate checks.
