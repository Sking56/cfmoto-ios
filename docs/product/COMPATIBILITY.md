# Compatibility

The only recorded motorcycle setup is a 2024 CFMoto 450NK in California and an iPhone 17 Pro running iOS 27.0.1. Dashboard firmware was not recorded. Results are owner observations, with no guarantee for another vehicle or OS build.

| Configuration | Evidence |
|---|---|
| MotoPlay Wi-Fi and EasyConnect | [Discovery](../engineering/HARDWARE_INTEGRATION.md#wifi-phone-002-easyconnect-endpoint-reached) and [moving test pattern](../engineering/HARDWARE_INTEGRATION.md#ec-bike-009-gate-4-lifecycle-confirmation) |
| Waze on the 450NK | [One-minute run](../engineering/HARDWARE_INTEGRATION.md#ec-bike-010-first-live-waze-projection) with readable portrait and landscape video. Negotiated 800 × 400 at 30 fps. Actual displayed FPS was not measured. |
| Locked iPhone | [Locking stopped sharing](../engineering/HARDWARE_INTEGRATION.md#ec-bike-011-gate-5-live-lifecycle-confirmation). Manual restart requires new consent. |
| Google Maps | [Phone-to-Mac capture](../engineering/verification/GATE_3_READINESS.md) observed. TFT use unverified. |
| Apple Maps | [Projection reported](../engineering/HARDWARE_INTEGRATION.md#ec-bike-014-connection-and-recovery-toggle-retest) on the 450NK. Readability, orientation and duration were not reported. |
| Five-minute session and manual restarts | [Reported working](../engineering/HARDWARE_INTEGRATION.md#ec-bike-013-five-minute-projection-and-first-connection-delay). [Initial connection freeze appears resolved on retest](../engineering/HARDWARE_INTEGRATION.md#ec-bike-014-connection-and-recovery-toggle-retest). |
| 30-minute sessions, automatic recovery and cellular data while joined | Physical checks pending. |
| Pairing and recovery toggle | The owner paired successfully. After an [earlier responsive retest](../engineering/HARDWARE_INTEGRATION.md#ec-bike-015-recovery-toggle-responsiveness), the freeze appears to recur after connection. |
| Other motorcycles and firmware | Untested |

A simulator can exercise the interface. Real QR scanning, Wi-Fi joining and display sharing need a physical iPhone. See [limitations](LIMITATIONS.md).
