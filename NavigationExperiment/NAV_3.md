# NAV-3 heading-up route preview

This experiment draws the selected route without surrounding streets. The offline demo uses a synthetic route and runs entirely on the Mac. No location permission, phone installation, network connection or motorcycle is required.

## Run the demo

From the NAV-3 checkout on a Mac with Xcode selected, run

```sh
swift test --filter NavGeometryTests
TZ=UTC swift run Nav3Ride build/nav3
open build/nav3/index.html
```

The player starts in daylight with US units. Select **First turn** to inspect the approach to Cedar Road. Choose **GPS gap** and press **Play** to see the last matched position hold through second 34. The warning replaces the route at second 35. **Recovery** jumps to the fresh fix at second 44.

The three-minute ride samples the renderer once per second. Playback at 4× or 10× speeds up the simulation. Use the scrubber to inspect individual frames. The generated PNGs, player and telemetry stay in the ignored build directory.

## How the position is calculated

1. **NAV-3A** indexes route vertices by cumulative meters. It interpolates the position on the matched segment, including across the international date line. The same remaining distance used by NAV-2 drives the vehicle marker.
2. **NAV-3B** smooths valid GPS course over the shortest arc. When moving without course, the route tangent supplies the heading. While stationary the view holds its orientation.
3. **NAV-3C** projects the route into an 800 × 400 frame. The vehicle sits below center so the route has more space ahead. Zoom widens as speed increases and tightens near the next turn.
4. **NAV-3D** draws upcoming and traveled segments separately. When the underlying tracker reports off-route, wrong-way, arrival or an uncertain position, the geometry yields to the corresponding NAV-2 card. The last matched position can remain visible for up to ten seconds after the last accepted fix.
5. **NAV-3E** exercises the complete pipeline with synthetic motion. Check bends and intersections, a stationary interval, GPS interruption and recovery, then arrival.

## Scope

The marker represents a route match and does not independently verify which street the rider is on. Parallel streets and intersections remain potential sources of error. This preview is for design evaluation only. The tester reported that the NAV-3F locked iPhone-to-Mac run worked. Duration and frame counts were not reported. Dashboard validation remains open. The [NAV-2E walking test](NAV_2E.md) remains available.

## NAV-3F live iPhone test

Open [Nav3.xcodeproj](Nav3.xcodeproj) in this checkout. Nav 3 installs separately from Nav 2. Select the Nav3 target and signing team, run on your iPhone, then disconnect the debugger and reopen Nav 3. No motorcycle or screen sharing is involved.

From this checkout’s root, prepare the Mac receiver. The last command is an optional six-second moving-route simulation followed by a disconnect test.

```sh
swift build --product VideoInspector
swift build --product Nav2Probe
python3 -u Tools/verify_nav2.py --moving-route --demo
```

Use trusted private Wi-Fi with peer access. The unencrypted preview may reveal your position, route, road names, speed and ETA. Choose a public destination in **Live**, allow location access and select **Test route on Mac**. A single tap routes to the selected result’s coordinates. Check the address in the selected destination panel. **Change** restores the previous results without repeating the search. Start the receiver in Terminal.

```sh
wifi_device=$(networksetup -listallhardwareports | awk '/Hardware Port: (Wi-Fi|AirPort)/ {getline; print $2; exit}')
wifi_ip=$(ipconfig getifaddr "$wifi_device")
caffeinate -i python3 -u Tools/verify_nav2.py --bind "$wifi_ip" --seconds 30 --preview
```

Enter the fresh code within 60 seconds, review consent and tap **Start moving route test**. Allow local network access. Use a safe walking area within Wi-Fi range. These are driving directions and the experiment is for observation only. Verify the phone preview and Mac show the same route, arrow and turn when tracking. The Mac reserves the bottom strip of the 800 × 400 video for freshness checks. The phone shows the original artwork. The live test uses night colors and US units.

After an unlocked run, start a new receiver in the same shell.

```sh
caffeinate -i python3 -u Tools/verify_nav2.py --bind "$wifi_ip" --seconds 120 --preview --after-lock
```

Start a new phone session. Wait for a usable position and the Mac prompt, lock the phone and press Return on the Mac. Remain locked for the full measurement. Check that guidance changes with movement and a location warning replaces stale geometry after ten seconds. A fresh fix should restore the route if still on course. Confirm that location use and transmission stop after receiver closure. A separate early stop can be tested with **Stop moving route test**. Each session ends within five minutes.

The receiver measures video continuity. Confirm lock and movement separately. Share only aggregate counters and observations. Omit codes, road names, addresses and screenshots of private routes.
