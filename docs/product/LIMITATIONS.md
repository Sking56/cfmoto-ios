# Limitations

The [combined navigation experiment](../../NavigationExperiment/NAV_13.md) needs device validation. Search result distances are straight-line estimates. Phone search maps require Apple Maps connectivity and dashboard street detail requires live or saved coverage.

- Only one [owner-reported 450NK configuration](COMPATIBILITY.md) has demonstrated short Waze projection. Apple Maps also projected on retest. Dashboard firmware, other motorcycles, cellular coexistence and sustained 30-minute physical operation remain unverified.
- The screen must remain on and unlocked for the tested workflow. Locking stopped sharing. Display sharing can reveal other apps and notifications.
- EasyConnect video is unencrypted at the application layer. The app cannot authenticate dashboard identity. Read [Privacy](PRIVACY.md).
- The owner reported a successful five-minute session and manual restarts. The earlier initial connection freeze appears resolved and direct restart succeeded on retest. Pairing succeeded, but the recovery toggle freeze appears to recur after connection despite an [earlier responsive retest](../engineering/HARDWARE_INTEGRATION.md#ec-bike-015-recovery-toggle-responsiveness). The owner reports all diagnostics checks passed. Automatic recovery still needs device verification. Recovery cannot renew sharing consent or apply a Wi-Fi profile.
- A displayed 30 fps setting is a negotiated rate. Phone counters cannot measure the TFT's rendered frame rate or end-to-end latency.
- This prototype has no audio, touch forwarding, handlebar input, telemetry, CAN/OBD integration or CarPlay support. It is intended for parked testing and has no production release.
