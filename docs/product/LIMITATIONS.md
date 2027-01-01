# Limitations

- Only one [owner-reported 450NK configuration](COMPATIBILITY.md) has demonstrated short Waze projection. Dashboard firmware, other motorcycles, cellular coexistence, Apple Maps projection and sustained 30-minute physical operation remain unverified.
- The screen must remain on and unlocked for the tested workflow. Locking stopped sharing. Display sharing can reveal other apps and notifications.
- EasyConnect video is unencrypted at the application layer. The app cannot authenticate dashboard identity. Read [Privacy](PRIVACY.md).
- The owner reported a successful five-minute session and manual restarts. Initial screen sharing can still appear frozen until the app is relaunched. The repeated Media 112 fix, automatic recovery and diagnostic export still need physical retesting. Recovery cannot renew sharing consent or apply a Wi-Fi profile.
- A displayed 30 fps setting is a negotiated rate. Phone counters cannot measure the TFT's rendered frame rate or end-to-end latency.
- This prototype has no audio, touch forwarding, handlebar input, telemetry, CAN/OBD integration or CarPlay support. It is intended for parked testing and has no production release.
