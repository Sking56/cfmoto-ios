# Capture

Gate 3 preparation: consent/metadata-only system capture probe, generation lifecycle and locked counters. No encoding, transmission, preview or saved pixels. Simulator reports capture unavailable; real capture needs owner-signed iPhone testing.

See [boundary/device checklist](../../docs/engineering/CAPTURE_PROBE.md). `python Tools/verify_capture_probe.py` checks SDK declarations, unsigned iPhone compilation, simulator UI and regressions. Gate 3 stays open until actual capture reaches the independent receiver and required physical cases pass.
