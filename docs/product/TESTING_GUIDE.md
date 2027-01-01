# Testing guide

Use your own parked 450NK. Keep the phone unlocked and silence notifications. Screen sharing can expose other apps. Read [Privacy](PRIVACY.md) before testing. No Mac receiver is required for dashboard tests.

1. In **Pairing & Wi-Fi**, scan MotoPlay's QR code, leave the address blank and join the matching network. If already connected, use **Verify Current Wi-Fi**.
2. Choose a duration, tap **Mirror Display to Bike** and read the sharing notice. Continue and approve the full display in iOS. Wait for the TFT to show the phone before switching apps.
3. After each run, record the result and check that the sharing indicator disappears and the dashboard returns to normal. Never include credentials, QR images or screen recordings in a report.

## Parked checks

- **Short startup check**. Select 1 minute. Start sharing after joining, open Waze once visible and stop as soon as movement is confirmed. Record Session, Handshake, Media starts, Display frames and any error. If startup stalls after approval, note the last progress label, whether Stop responds and which of the three consent timings appeared in Mirroring diagnostics. A manual restart while still connected can check the intermittent startup failure. There is no need to leave the motorcycle powered for an extended parked test.
- **TEST-PROJ-001**. The 30-minute physical endurance criterion remains open. Use the [Mac-only stress test](../engineering/EASYCONNECT_SIMULATOR.md#mac-only-display-stress-test) for extended protocol coverage without powering the bike. Record any interruption separately.
- **TEST-PROJ-002**. Repeat the short check with Apple Maps.
- **TEST-STOP-001**. Stop early using the system indicator, then repeat using the app's Stop button. Confirm counters settle and sharing stays off until a new manual start.
- **TEST-REC-001**. Use a separate five-minute test with a neutral screen. Enable **Retry once if disconnected** before starting. Once video is moving, briefly interrupt the dashboard link and restore the same network and MotoPlay service. Observe whether video resumes and check reconnects versus attempts. If Wi-Fi does not return or the dashboard changes address, expect a stop. On another attempt, stop during recovery and check that video stays off. Do not use this test during an endurance run.
- **TEST-LOG-001**. After sharing ends, find **Mirroring diagnostics** below the dashboard session. Tap **Export Diagnostics** and choose Copy to inspect the JSON locally. Check that only counters, timing, thermal labels and app-defined states or reasons appear. Save desired results before another mirror attempt replaces them.

Recovery and export require device verification. A completed session on the phone alone cannot establish continuous TFT playback.

## Developer checks

Run `python Tools/verify_repository.py`, `python -m unittest discover -s Tests -p 'test_*.py'` and the native checks in `Tools/verify_xcode.py` on a suitable Mac. The separate [Mac capture receiver](../engineering/CAPTURE_RECEIVER.md) uses a temporary receiver code and does not test dashboard connectivity.
