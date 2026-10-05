# OpenCFMoto iOS

Research-stage native iOS proof of concept for mirroring an iPhone onto the CFMoto 450NK MotoPlay / Carbit / EasyConnect TFT.

The controlling brief is [CFMoto_IOS_MVP_V1.md](CFMoto_IOS_MVP_V1.md). Start with [engineering status](docs/engineering/STATUS.md), [task tracking](docs/engineering/MVP_TASKS.md), and [product limitations](docs/product/LIMITATIONS.md).

This is a research prototype. The Swift QR/protocol/negotiation core and synthetic Python dashboard peer are independently reviewed/tested. Gate 2 adds actual synthetic H.264 encoding and independent receiver decode, approved at `603be12`; [evidence](docs/engineering/verification/GATE_2_HOST.md). Local Gate 3 preparation adds metadata capture and an opt-in, finite encrypted LAN receiver test, not bike mirroring. The owner reports a first phone-to-Mac decode PASS with 227 frames at 800x384; [physical run record](docs/engineering/HARDWARE_INTEGRATION.md#cap-phone-005-lan-receiver-decode). Camera pairing, production EasyConnect networking, visual map fidelity/background continuity and TFT projection remain unverified. No hardware compatibility is claimed. See [LAN test and privacy boundary](docs/engineering/CAPTURE_RECEIVER.md).

## Development

Open `OpenCFMoto.xcodeproj` on a Mac with Xcode and an iOS 27 or newer SDK. The minimum deployment target follows the brief: iOS 27.0. Choose your own development team and unique bundle identifier for physical-device installation; no team or signing credentials are stored here.

```sh
python Tools/verify_repository.py
python -m unittest discover -s Tests -p 'test_*.py' -v
python Tools/verify_xcode.py
python Tools/verify_gate2.py
python Tools/verify_capture_probe.py
```

Use Python 3.10+; the shell's default Python may be older. The first two commands are portable foundation checks. The third requires macOS, Xcode, and an installed iOS 27+ iPhone simulator and performs build/analyze plus a launch UI test. It fails explicitly if those prerequisites are unavailable. The fourth uses macOS/Swift 6/VideoToolbox for host tests, synthetic loopback negotiation and receiver video decode; local socket access is required. `verify_gate1.py` remains available for legacy protocol cases. Host checks do not establish that the iOS app compiles or projects anything.

CI is configured in `.github/workflows/ci.yml`. Committed history, four research branches and the `mvp-gate-0` tag have been uploaded to [Sking56/cfmoto-ios](https://github.com/Sking56/cfmoto-ios); local `main` tracks `origin/main`. Native and hosted CI results require their own verification. The [engineering index](docs/engineering/README.md) describes research and verification records. The [product index](docs/product/README.md) describes what a tester can currently do.

Licensing is undecided for this new repository; see [LICENSE](LICENSE). Reference research must preserve upstream provenance and must not silently copy code.

Gate 1/2 are published to GitHub at main `817e8e7`, including reviewed branches and milestone tags; [upload evidence](docs/engineering/verification/UPLOAD_GATE_2.md). The local capture continuation is independently approved/verified at source `73b4857`, not uploaded or a completed Gate 3; [exact checks](docs/engineering/verification/CAPTURE_PROBE.md). Its extra verifier checks iOS SDK/unsigned iPhone compilation, simulator-unavailable UI, lifecycle metadata and prior regressions, not real consent/capture. Follow the [capture checklist](docs/engineering/CAPTURE_PROBE.md) and [current status](docs/engineering/STATUS.md). Hosted CI, signed-device and hardware evidence remain pending.

The subsequent opt-in LAN increment on `codex/capture-receiver` is independently approved/verified at `7b1ab0c` and integrated into local `main` at `ad068e3`, with owner-local signing/formatting preserved; [checks and limits](docs/engineering/verification/CAPTURE_RECEIVER.md). Phone-to-Mac decode is now owner-reported successful; exact installed revision, pixel preview and complete Gate 3 acceptance remain pending. No further upload is claimed.
