# OpenCFMoto iOS

**[Ride Display Alpha 2](NavigationExperiment/ALPHA_2.md)** is the combined navigation and phone-mirroring test candidate. Open [Alpha2.xcodeproj](NavigationExperiment/Alpha2.xcodeproj) for this build. Its device acceptance checks are pending.

## Earlier mirroring prototype

A native iPhone screen-mirroring prototype for the CFMoto 450NK MotoPlay dashboard. The owner reported [readable Waze projection](docs/engineering/HARDWARE_INTEGRATION.md#ec-bike-010-first-live-waze-projection) on a 2024 450NK with an iPhone 17 Pro running iOS 27.0.1. Other firmware and longer physical sessions are unverified. Gate 6 is in progress. This prototype remains separate from the Alpha 2 target.

The separate [NAV-0 walking test](NavigationExperiment/README.md) explores native card generation during phone lock. The [30-minute locked phone-to-Mac test](docs/engineering/NAV_0_FEASIBILITY.md#locked-endurance) passed with synthetic cards. Later NAV builds demonstrated locked projection on the owner’s 450NK. Locked multi-stop transitions remain open.

[Run the NAV-2 offline maneuver simulator](NavigationExperiment/NAV_2.md) to preview synthetic rides on a Mac.

[Preview the NAV-3 moving route](NavigationExperiment/NAV_3.md) with heading, speed-dependent zoom and synthetic GPS.

[Set up the NAV-4 dashboard experiment](NavigationExperiment/NAV_4.md) for direct route projection to a parked motorcycle.

## Try a short parked test

Follow [installation](docs/product/INSTALLATION.md) and [setup](docs/product/SETUP_GUIDE.md). On **My bike**, tap **Scan QR**, check the network name and tap **Join Wi-Fi**. Tap **Mirror Display to Bike**, review the warning and approve sharing in iOS. Each step requires your action. **Advanced Pairing** still offers URL import and connection checks. No Mac receiver is required.

**Until stopped** is the default. Keep the phone unlocked, watch the active status and tap **Stop** when finished. Lock-screen mirroring is unsupported. For a timed check, use the gear to open **Settings → Mirroring diagnostics** before starting. **EasyConnect video is unencrypted at the application layer** and the receiver is unauthenticated. Use only your own parked dashboard and read [Privacy](docs/product/PRIVACY.md).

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

The local `archive/research-prototype` branch retains the research prototype starting at `f938174` and its separate showcase. The offline copy is local. No remote push or alpha release is implied. See [LICENSE](LICENSE) for licensing status.
