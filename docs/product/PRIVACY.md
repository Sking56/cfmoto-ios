# Privacy

This research app captures a system-approved source only after you tap Start Capture and approve sharing. Full-display sharing may include notifications and other apps. Metadata mode is the default; it counts frames and records dimensions/format in memory without transmitting or saving screen content.

The optional LAN Receiver test sends encoded screen content over a certificate-pinned TLS connection to the private Wi-Fi Mac endpoint you explicitly enter. The temporary receiver code/token stays in memory and is not saved in settings. The finite Mac receiver decodes in memory and prints counts/dimensions only; it neither displays nor records phone pixels. This does not connect to a bike, provide analytics, or export screen diagnostics. Use a neutral screen on trusted Wi-Fi and do not share receiver codes. Stop, system stop-sharing, receiver failure or the test deadline ends transmission; there is no automatic restart. Screen-off operation is unsupported for the owner's observed setup.

The separate synthetic host fixture can inspect invented pixels for testing. Never run its fixture option with real phone content. Camera/microphone access, audio transmission, pairing and TFT projection are not implemented. See [test boundary and checklist](../engineering/CAPTURE_RECEIVER.md).
