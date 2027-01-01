# Troubleshooting

Keep tests short and stationary. If you are unsure whether sharing is still active, check the iOS sharing indicator and stop there first.

| Observation | What to check |
|---|---|
| No pairing or duration controls | Use **Scan QR** on home when unpaired or open **Advanced Pairing** for URL import and checks. The **Settings** gear opens **Mirroring diagnostics** for timed tests. Controls are disabled during work. Check the installed branch and build. Older milestone builds have fewer controls. |
| Retry toggle freezes | The owner paired successfully but the freeze appears to recur after connection. If the app stops responding while idle, record whether Wi-Fi was connected and whether **Done** worked. Leave retry off for the next check. If sharing is active, stop it with the iOS indicator. |
| QR scanner unavailable | Use a physical iPhone, check camera access or import your own pairing URL locally. Never send the QR or URL for diagnosis. |
| Pairing authentication is not supported | Check **QR authentication** and the app revision. The tested bike used WPA personal. Record only the short authentication label. |
| Joined without internet or Router is blank | Check the exact QR network name. Leave the address blank, then try **Verify Current Wi-Fi** and **Find Dashboard**. |
| No dashboard service | Confirm MotoPlay is open and local network access is allowed. Stop and retry with a single dashboard visible. |
| Mirror button unavailable | Confirm the pairing was imported, the address field is empty and no previous test is running or stopping. End any other capture first. |
| Sharing prompt is slow | Look for the inline confirmation and tap **Continue to Screen Sharing** once. Stay on the page until the picker appears. Cancel or stop before starting another attempt. |
| Sharing approved but no picture | Check the progress text on home. It distinguishes capture startup, waiting for a complete frame, Wi-Fi, discovery and dashboard startup. Use **Stop** if available or the iOS sharing indicator. If the app is unresponsive, the owner found that force-quitting and relaunching usually helped. Confirm sharing has ended before restarting. |
| Deadline immediately after joining | Note the timeout text and whether scrolling works. Confirm Wi-Fi, wait for MotoPlay and manually retry. The new build allows a short wait after joining. |
| Handshake 5/5, Media 112 and unexpected command order | A repeated start caused this error in Mac tests. The fix awaits bike confirmation. Record **Media starts**, **Session** and whether video appeared. One brief retry is sufficient. |
| Projection stops on switching apps | Wait for visible TFT video before leaving the home screen. Keep the iPhone unlocked. The HELLO pattern ends when backgrounded. |
| Portrait side bars | Rotate a supported app to landscape. The app fits the screen into the negotiated canvas while preserving its aspect ratio. |
| Preview unavailable | Wait for teardown and check **Mirroring diagnostics**. A new attempt replaces the previous report. **Export Diagnostics** opens a read-only preview when JSON is available. |
| No export button | End or cancel the mirror attempt and allow teardown to settle. Open **Settings → Mirroring diagnostics**. Older builds lack this feature. |

If a problem repeats, record only the relevant status, timing, counters and error. Omit credentials, service names, addresses, account identifiers, screen images and map contents. See [Privacy](PRIVACY.md).
