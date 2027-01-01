# Testing guide

Use your own parked 450NK. Keep the phone unlocked and silence notifications. Screen sharing can expose other apps. Read [Privacy](PRIVACY.md) before testing. No Mac receiver is required for dashboard tests.

1. On home, tap **Scan QR** and scan MotoPlay's code. Check the network name before tapping **Join Wi-Fi**. If already connected, use **Verify Current Wi-Fi** in **Advanced Pairing**.
2. Close pairing, choose a duration on home, tap **Mirror Display to Bike** and read the sharing notice. Continue and approve the full display in iOS. Wait for the TFT to show the phone before switching apps.
3. After each run, record the result and check that the sharing indicator disappears and the dashboard returns to normal. Never include credentials, QR images or screen recordings in a report.

## Parked checks

- **Short startup check**. Select 1 minute. Start sharing after joining, open Waze once visible and stop as soon as movement is confirmed. Record Session, Handshake, Media starts, Display frames and any error. If startup stalls after approval, note the last progress label, whether Stop responds and which of the three consent timings appeared in Mirroring diagnostics. A manual restart while still connected can check the intermittent startup failure. There is no need to leave the motorcycle powered for an extended parked test.
- **TEST-PROJ-001**. The 30-minute physical endurance criterion remains open. Use the [Mac-only stress test](../engineering/EASYCONNECT_SIMULATOR.md#mac-only-display-stress-test) for extended protocol coverage without powering the bike. Record any interruption separately.
- **TEST-PROJ-002**. Repeat the short check with Apple Maps.
- **TEST-STOP-001**. Stop early using the system indicator, then repeat using the app's Stop button. Confirm counters settle and sharing stays off until a new manual start.
- **TEST-REC-001**. Use a separate five-minute test with a neutral screen. Enable **Retry once if disconnected** before starting. Once video is moving, briefly interrupt the dashboard link and restore the same network and MotoPlay service. Observe whether video resumes and check reconnects versus attempts. If Wi-Fi does not return or the dashboard changes address, expect a stop. On another attempt, stop during recovery and check that video stays off. Do not use this test during an endurance run.
- **TEST-LOG-001**. After teardown, open **Diagnostics** from home. Tap **Export Diagnostics** to inspect the read-only JSON. Check `schemaVersion` is 1 and only allowed metrics and app-defined status fields appear. Close with **Done** or optionally open and cancel **Share JSON** without sending. **Clear Diagnostics** removes the report.

## Optional on-device check without a bike

Use an existing pairing or, only on a clean app with no user pairing, import the local synthetic URL below. Never overwrite a user's pairing. The app parses the URL locally.

`https://pairing.example.invalid/?ssid=SYNTHETIC-AP&pwd=fixture-only-0001&auth=wpa2-psk&action=9`

Never tap Join. Select **Mirror Display to Bike**, then **Continue to Screen Sharing** and cancel the picker before consent. Inspect the Stopped report through **Export Diagnostics**, then close with **Done**. Optionally open and cancel the share sheet without sending. Choose **Clear Diagnostics** and check that the report disappears. No external sending is needed. This procedure does not establish a pass until performed.

The [owner reports all diagnostics checks passed](../engineering/HARDWARE_INTEGRATION.md#ec-bike-016-owner-diagnostics-confirmation). Recovery and physical endurance remain separate checks. A completed session on the phone alone cannot establish continuous TFT playback.

## Developer checks

Run `python Tools/verify_repository.py`, `python -m unittest discover -s Tests -p 'test_*.py'` and the native checks in `Tools/verify_xcode.py` on a suitable Mac. The separate [Mac capture receiver](../engineering/CAPTURE_RECEIVER.md) uses a temporary receiver code and does not test dashboard connectivity.
