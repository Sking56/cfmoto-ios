# Engineering index

Start with [status](STATUS.md), [task tracking](MVP_TASKS.md), [requirements](PRODUCT_REQUIREMENTS.md) and the [MVP brief](../../CFMoto_IOS_MVP_V1.md). The [hardware log](HARDWARE_INTEGRATION.md) records individual observations and limitations.

The [locked-phone navigation feasibility plan](NAV_0_FEASIBILITY.md) covers the next major revision after the mirroring MVP.

## Current implementation

- [System architecture](SYSTEM_ARCHITECTURE.md) and [session lifecycle](STATE_MACHINE.md)
- [Pairing, discovery, recovery and diagnostics](PAIRING_WIFI.md)
- [EasyConnect commands and framing](EASYCONNECT_PROTOCOL.md) and [legacy identity](LEGACY_IDENTITY.md)
- [Capture probe](CAPTURE_PROBE.md), [Mac receiver](CAPTURE_RECEIVER.md), [private preview](CAPTURE_PREVIEW.md) and [video pipeline](VIDEO_PIPELINE.md)
- [Test architecture](TEST_ARCHITECTURE.md), [dashboard simulator](DASH_SIMULATOR.md) and [Mac-only endurance test](EASYCONNECT_SIMULATOR.md#mac-only-display-stress-test)
- [Security and privacy](SECURITY_PRIVACY.md), [risks](RISKS.md), [decisions](DECISIONS.md) and [licensing](LICENSING.md)

## Research and milestone evidence

[Reference research](OPENCFMOTO_RESEARCH.md), [networking research](NETWORKING.md) and [iOS platform research](IOS_PLATFORM.md) describe the original assumptions. Later evidence supersedes early availability claims. The [Mac handoff](MAC_HANDOFF.md) preserves historical setup notes.

| Milestone | Evidence |
|---|---|
| Gate 0 | [Research](verification/GATE_0.md) and [cross-review](verification/CROSS_REVIEW.md) |
| Gate 1 | [Host protocol hardening](verification/GATE_1_HARDENING.md) |
| Gate 2 | [Synthetic decode](verification/GATE_2_HOST.md) |
| Gate 3 | [Capture readiness](verification/GATE_3_READINESS.md) |
| Gate 4 | [450NK lifecycle](HARDWARE_INTEGRATION.md#ec-bike-009-gate-4-lifecycle-confirmation) |
| Gate 5 | [Waze and manual restart](HARDWARE_INTEGRATION.md#ec-bike-011-gate-5-live-lifecycle-confirmation) |
| Gate 6 | [Mac verification](verification/GATE_6_HOST.md), [current status](STATUS.md) and [parked retest guide](../product/TESTING_GUIDE.md) |

Historical independent reviews cover their named revisions. The development branch still requires release-candidate review.
