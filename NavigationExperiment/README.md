# NAV-0 walking test

For separate route planning work, see [NAV-1](NAV_1.md).

Can an iPhone keep generating and sending fresh maneuver cards while locked? This standalone iOS 27 experiment uses synthetic instructions. Never follow them for directions. No bike, routing service or screen sharing is involved.

![Example of the synthetic 800 × 400 card](turn-card.png)

## Check the receiver on the Mac

From the root of the NAV-0 checkout with Xcode selected, run

```sh
swift build --scratch-path build/SwiftPM --product VideoInspector
swift build --scratch-path build/SwiftPM --product Nav0Probe
python3 -u Tools/verify_nav0.py
```

Expect three loopback scenarios and PASS. The Mac decodes H.264 and reads a counter from the pixels. Live frames must advance. The freeze case must keep delivering the same card for at least 15 seconds. The final case resets the media socket and checks that the sender exits. This covers neither Bonjour on a real LAN nor locked iOS execution.

## Prepare the phone

1. Open `NavigationExperiment/Nav0.xcodeproj`. Select the Nav0 target and your development team. Use a unique bundle identifier if required. Keep signing changes local. This project installs separately from OpenCFMoto.
2. Run once on the phone, stop in Xcode, then launch Nav0 from the Home Screen without a debugger. Leave it foregrounded. Keep the Mac awake.
3. Connect both devices to the same trusted private Wi-Fi network with peer access. The six-character Bonjour code selects a receiver and is publicly advertised. It provides no authentication. The video is unencrypted. Location updates drive coarse progress locally, so movement may be inferred from card changes. No coordinates or screen images are needed by the receiver.
4. From the same checkout, find the Mac Wi-Fi address and start a short unlocked baseline.

```sh
wifi_device=$(networksetup -listallhardwareports | awk '/Hardware Port: (Wi-Fi|AirPort)/ {getline; print $2; exit}')
wifi_ip=$(ipconfig getifaddr "$wifi_device")
caffeinate -i python3 -u Tools/verify_nav0.py --bind "$wifi_ip" --seconds 30
```

Enter the new code on the phone within 60 seconds, select 5 min and tap **Start walking test**. Allow Local Network and location while using the app. If setup times out, restart the receiver with a fresh code. The Mac accepts TCP 10930 and connects back to 10922, 10921 and 10920 on the phone. It prints counters, without a video window. Expect OBSERVED and a receiver closure on the phone when the interval ends. Use Stop to end early.

## Measure a locked interval

After the baseline succeeds, start a fresh run with the same steps and a new code.

```sh
caffeinate -i python3 -u Tools/verify_nav0.py --bind "$wifi_ip" --seconds 120 --after-lock
```

Wait for the Mac prompt, lock the iPhone, then press Return on the Mac within 90 seconds. The measurement starts with the next decoded frame. Keep the phone locked and in Wi-Fi range. Include a short walk and a stationary interval. Wait for the Mac to finish before unlocking to check phone stats.

Only after a successful smoke test, repeat with `--seconds 1800 --after-lock` and a **35 min** phone limit. Record actual lock duration, movement, location update count and gaps, rendered and sent counts, peak thermal state, battery change and the Mac summary. Do not share addresses or the receiver code.

OBSERVED with `locked_certified: false` means the Mac measured fresh pictures. Only the operator can confirm continuous lock. An unlock, reconnect, gap above five seconds or serious thermal event invalidates the long run. See the [decision criteria](../docs/engineering/NAV_0_FEASIBILITY.md) before proceeding to NAV-1.
