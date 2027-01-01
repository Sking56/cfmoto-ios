# Changelog

## Unreleased · Gate 6

- Simplified home to **My bike** with a generic motorcycle drawing. **Scan QR**, **Join Wi-Fi** and **Mirror Display to Bike** are separate actions. Sharing requires explicit consent. **Advanced Pairing** remains available.
- Moved **Retry once if disconnected**, diagnostics, developer tools and connection details into **Settings**. Settings controls are disabled during work. Home shows active status and **Stop**.
- Defaulted mirroring to **Until stopped** with no app timer. The 1, 5, 15 and 30-minute presets are available for diagnostic runs only. Lock-screen mirroring remains unsupported.
- The owner paired successfully but reports that the recovery toggle freeze appears to recur after connection. The cause remains open.
- Recorded the owner's earlier diagnostics confirmation in [EC-BIKE-016](docs/engineering/HARDWARE_INTEGRATION.md#ec-bike-016-owner-diagnostics-confirmation).
- Moved screen stream setup and teardown off the UI thread and added post-approval progress and timing. The first-connection freeze still needs a device retest.
- Updated recovery to recognize the first completed video write without waiting for a second dashboard pull.
- Added post-join timing, thermal and video counters and user-initiated JSON export.
- Added one optional reconnect within the original sharing session and any selected diagnostic time limit. Stop cancels recovery.
- Fixed an ordering error reproduced when a second Media 112 arrived during an outstanding response or video pull. Physical retest pending.
- Added [Mac-only endurance testing](docs/engineering/EASYCONNECT_SIMULATOR.md#mac-only-display-stress-test) and checks for the built app's screen, local network and QR permissions.

## Milestones

- **Gate 5**. The owner observed readable Waze on the 450NK TFT, early stop, manual restart and normal dashboard restoration.
- **Gate 4**. QR import, Wi-Fi discovery and a moving HELLO 450NK pattern reached the dashboard.
- **Gate 3**. Full-display capture, orientation handling and finite H.264 delivery to the Mac receiver.
- **Gates 0–2**. Research, Swift protocol implementation, synthetic dashboard, video encoding and independent decoding.

See [hardware evidence](docs/engineering/HARDWARE_INTEGRATION.md) and [release status](docs/engineering/STATUS.md) for remaining checks. No alpha release has been published.
