# Capture

Gate 3 preparation: system-consented capture, generation lifecycle and locked counters. Metadata mode is the default. Optional LAN mode admits at most one captured input/layout to serial H.264 encoding and sends bounded units to a finite certificate-pinned receiver. Orientation normalization uses at most two pooled same-format surfaces, with metadata-only padding removal and aspect-preserving fit at 800 x 384. No recording is saved; the receiver's optional live preview is explicit. Simulator reports capture unavailable; actual phone-to-Mac delivery needs owner-signed testing. See [receiver checklist](../../docs/engineering/CAPTURE_RECEIVER.md).

See [boundary/device checklist](../../docs/engineering/CAPTURE_PROBE.md). `python Tools/verify_capture_probe.py` checks SDK declarations, unsigned iPhone compilation, simulator UI and regressions. Gate 3 stays open until actual capture reaches the independent receiver and required physical cases pass.
