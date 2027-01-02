# NAV-2E selected route to Mac

Nav2 is a separate iPhone test app. It connects the selected live route from the [planner](NAV_1D.md) to [maneuver tracking](NAV_2.md) and the 800 × 400 Mac receiver. The MVP and the two earlier apps can stay installed. No motorcycle or screen sharing is involved.

## Prepare the Mac

From the root of the NAV-2 checkout, build the tools. The demo sends synthetic GPS fixes through the same RideStream, encoder, four-channel EasyConnect connection and decoder on loopback. A short window opens, followed by a separate disconnect check.

```sh
swift build --product VideoInspector
swift build --product Nav2Probe
python3 -u Tools/verify_nav2.py --demo
```

Omit `--demo` for the same test without a window. The receiver verifies a changing marker in the bottom strip. The sender checks a transition from a left turn to a destination approach. These are independent of GPS delivery on a physical device.

## Unlocked baseline

1. Open [Nav2.xcodeproj](Nav2.xcodeproj), select the Nav2 target, set your signing team, choose a unique bundle identifier if needed and run on the phone. Stop debugging and reopen Nav 2 from the Home Screen.
2. Use trusted private Wi-Fi with peer access and internet for Apple Maps. Search in **Live**, allow location while using the app and choose a public destination. Select the desired alternative and tap **Test route on Mac**. Demo routes only offer static previews.
3. Start the receiver with the following commands in the same Terminal window.

```sh
wifi_device=$(networksetup -listallhardwareports | awk '/Hardware Port: (Wi-Fi|AirPort)/ {getline; print $2; exit}')
wifi_ip=$(ipconfig getifaddr "$wifi_device")
caffeinate -i python3 -u Tools/verify_nav2.py --bind "$wifi_ip" --seconds 30 --preview
```

4. Enter the new six-character code within 60 seconds, review the disclosure and start the walking test. Allow local network access if prompted. If setup times out, restart the Mac command for a fresh code. The code is advertised on Bonjour. It provides no authentication. Anyone with access to the unencrypted stream could see road names, instructions, speed, ETA and remaining distance.
5. Keep the phone unlocked and compare the preview with the selected route. The first card may indicate uncertain location. Check the distance changes with movement. These are driving directions. Use a safe pedestrian area within Wi-Fi range and never follow the experiment as walking guidance. Each phone session has a five-minute cap. Normal receiver closure should end the stream earlier.

## Locked check

After the baseline, start a fresh receiver, enter its new code and start a new test.

```sh
caffeinate -i python3 -u Tools/verify_nav2.py --bind "$wifi_ip" --seconds 120 --preview --after-lock
```

Wait for the Mac prompt and a usable location, lock the phone and press Return on the Mac. Remain locked until measurement completes. A helper can check the preview while you move. Confirm lock manually. OBSERVED counts fresh pictures, including warning cards. Verify movement changes the guidance separately. After the first usable fix, the last card can stay visible for up to ten seconds from the fix timestamp. A longer gap should show the location warning. Until the first fix, the warning appears immediately. Incoming fixes older than five seconds are still rejected. The receiver’s separate five-second video freshness check is unchanged. The phone can also report an off-route or wrong-way state. No rerouting is attempted.

Check **Stop walking test** in a separate short session. Early closure should interrupt the receiver. Verify that location use ends and the frame counters stop. Report aggregate counters, longest gap, step changes and final status. Omit codes, addresses, routes and screenshots of private locations. No automatic recording is created.
