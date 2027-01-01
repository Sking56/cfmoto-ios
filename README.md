# OpenCFMoto iOS

A research prototype for projecting an iPhone display to the CFMoto 450NK MotoPlay dashboard. Explore the path from protocol research to a working native prototype, with independent loopback verification and separately recorded owner observations.

**Research archive** · Swift / SwiftUI · iPhone + 450NK · No production release

<table>
  <tr>
    <td align="center"><img width="190" src="docs/archive/prototype-home.png" alt="Prototype home screen"><br>Home</td>
    <td align="center"><img width="190" src="docs/archive/prototype-pairing.png" alt="Prototype pairing screen"><br>Pairing</td>
    <td align="center"><img width="190" src="docs/archive/prototype-diagnostics.png" alt="Prototype diagnostics screen"><br>Diagnostics</td>
  </tr>
</table>

## Research to projection

| Gate | Work and evidence |
|---|---|
| 0 · Research | [Protocol, platform and licensing research](docs/engineering/verification/GATE_0.md) and cross-review |
| 1 · Protocol | [Bounded parsing and writer hardening](docs/engineering/verification/GATE_1_HARDENING.md) |
| 2 · Video | [Synthetic H.264 and independent decode](docs/engineering/verification/GATE_2_HOST.md) |
| 3 · Capture | [Finite iPhone-to-Mac capture readiness](docs/engineering/verification/GATE_3_READINESS.md) |
| 4 · Dashboard | [450NK pattern and lifecycle observations](docs/engineering/HARDWARE_INTEGRATION.md#ec-bike-009-gate-4-lifecycle-confirmation) |
| 5 · Live display | [Waze projection and manual stop/restart](docs/engineering/HARDWARE_INTEGRATION.md#ec-bike-011-gate-5-live-lifecycle-confirmation) |
| 6 · Reliability | [Mac endurance and recovery checks](docs/engineering/verification/GATE_6_HOST.md), [owner observations](docs/engineering/HARDWARE_INTEGRATION.md) and [open tasks](docs/engineering/MVP_TASKS.md) |

Mac loopback checks use synthetic video and independent decoding. The 30-minute Mac run decoded 31,064 frames. The owner separately reported five-minute bike projection, manual restarts and Apple Maps projection. Automatic recovery, signed phone export and 30-minute physical endurance remain unproven. Firmware coverage and release acceptance remain open.

## Explore and restore

- [Engineering index](docs/engineering/README.md) links architecture, research and verification records.
- [Protocol tools](Tools/verify_gate2.py), [recovery verifier](Tools/verify_recovery.py) and [integrated checks](Tools/verify_capture_probe.py) provide host workflows.
- [Testing guide](docs/product/TESTING_GUIDE.md) separates optional device checks from Mac automation.

The original code snapshot is `f9381744b9ddaee6d10e14854dbd31a120dcefb8`. In a clone containing this commit, create a separate checkout to inspect or rebuild it.

```sh
git worktree add --detach ../cfmoto-research-snapshot f9381744b9ddaee6d10e14854dbd31a120dcefb8
cd ../cfmoto-research-snapshot
python3 Tools/verify_repository.py
python3 -m unittest discover -s Tests -p 'test_*.py'
```

Native checks require a Mac with the documented Xcode and iOS SDK. EasyConnect video is unencrypted at the application layer and dashboard identity is unauthenticated. Use only a trusted, parked test setup. Read [Privacy](docs/product/PRIVACY.md) and [licensing](docs/engineering/LICENSING.md) before use or redistribution.

## Historical README

A native iPhone screen-mirroring prototype for the CFMoto 450NK MotoPlay dashboard. The owner reported [readable Waze projection](docs/engineering/HARDWARE_INTEGRATION.md#ec-bike-010-first-live-waze-projection) on a 2024 450NK with an iPhone 17 Pro running iOS 27.0.1. Other firmware and longer physical sessions are unverified. Gate 6 is in progress. There is no alpha release yet.

## Try a short parked test

Follow [installation](docs/product/INSTALLATION.md) and [setup](docs/product/SETUP_GUIDE.md). Open **Pairing & Wi-Fi** near the bottom of the main screen. The dashboard workflow does not require a Mac receiver. Keep your phone unlocked. **EasyConnect video is unencrypted at the application layer** and the receiver is unauthenticated. Use only your own parked dashboard and read [Privacy](docs/product/PRIVACY.md).

- [User guide](docs/product/USER_GUIDE.md) covers projection, stopping, retries and reports.
- [Troubleshooting](docs/product/TROUBLESHOOTING.md) separates Wi-Fi, handshake and display issues.
- [Compatibility](docs/product/COMPATIBILITY.md) lists observations and remaining checks.

## Development and verification

The [MVP brief](CFMoto_IOS_MVP_V1.md), [engineering status](docs/engineering/STATUS.md) and [task tracker](docs/engineering/MVP_TASKS.md) record scope and evidence. See the [engineering index](docs/engineering/README.md) for architecture, protocol research and historical reviews.

Run the portable checks with Python 3.10 or newer from the repository root.

```sh
python3 Tools/verify_repository.py
python3 -m unittest discover -s Tests -p 'test_*.py'
```

For the integrated host, simulator and unsigned iPhone checks, run `python3 Tools/verify_capture_probe.py` on a Mac with Xcode and an iOS 27 or newer SDK and iPhone simulator runtime. The separate [Mac-only endurance check](docs/engineering/EASYCONNECT_SIMULATOR.md#mac-only-display-stress-test) exercises a synthetic display over loopback. See [Testing](docs/product/TESTING_GUIDE.md) for checks that require a phone and motorcycle.

Milestones through [Gate 5](https://github.com/Sking56/cfmoto-ios/tree/mvp-gate-5) have been published. Local work on `codex/gate-6-reliability` includes experimental changes beyond that checkpoint. See [LICENSE](LICENSE) for licensing status.
