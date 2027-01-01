# Testing guide

Use your own parked 450NK. Keep the phone unlocked and silence notifications. Screen sharing can expose other apps. Read [Privacy](PRIVACY.md) before testing. No Mac receiver is required for dashboard tests.

1. In **Pairing & Wi-Fi**, scan MotoPlay's QR code, leave the address blank and join the matching network. If already connected, use **Verify Current Wi-Fi**.
2. Choose a duration, tap **Mirror Display to Bike** and read the sharing notice. Continue and approve the full display in iOS. Wait for the TFT to show the phone before switching apps.
3. After each run, record the result and check that the sharing indicator disappears and the dashboard returns to normal. Never include credentials, QR images or screen recordings in a report.

## Parked checks

- **TEST-PROJ-001**. Select 30 minutes before joining. Start immediately after joining and open Waze. Check orientation and movement periodically, including just before the end. Record any interruption even if recovery works. See the [fresh join checklist](../engineering/PAIRING_WIFI.md#gate-6-fresh-join-check).
- **TEST-PROJ-002**. Repeat with Apple Maps.
- **TEST-STOP-001**. Stop early using the system indicator, then repeat using the app's Stop button. Confirm counters settle and sharing stays off until a new manual start.
- **TEST-REC-001**. Use a separate five-minute test with a neutral screen. Enable **Retry once if disconnected** before starting. Once video is moving, briefly interrupt the dashboard link and restore the same network and MotoPlay service. Observe whether video resumes and check reconnects versus attempts. If Wi-Fi does not return or the dashboard changes address, expect a stop. On another attempt, stop during recovery and check that video stays off. Do not use this test during an endurance run.
- **TEST-LOG-001**. After sharing ends, find **Mirroring diagnostics** below the dashboard session. Tap **Export Diagnostics** and choose Copy to inspect the JSON locally. Check that only counters, timing, thermal labels and app-defined states or reasons appear. Save desired results before another mirror attempt replaces them.

Recovery and export require device verification. A completed session on the phone alone cannot establish continuous TFT playback.

## Developer checks

Run `python Tools/verify_repository.py`, `python -m unittest discover -s Tests -p 'test_*.py'` and the native checks in `Tools/verify_xcode.py` on a suitable Mac. The separate [Mac capture receiver](../engineering/CAPTURE_RECEIVER.md) uses a temporary receiver code and does not test dashboard connectivity.
