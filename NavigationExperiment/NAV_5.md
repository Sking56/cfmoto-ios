# NAV-5 · Rerouting and route entry

Open [Nav5.xcodeproj](Nav5.xcodeproj) and select **Nav5**. The separate bundle identifier allows Nav 4 and Nav 5 to coexist. Configure signing for the new target with Hotspot Configuration and Access WiFi Information. Use the [parked test procedure](NAV_4F.md) with Nav5 selected throughout.

The rider confirmed that Nav 4 projected to the bike. Lock duration and sustained operation were not reported for that run. Nav 5 adds a green **QR scanned successfully** confirmation. This confirms parsing only. Join Wi-Fi if needed and use **Verify and start projection** for dashboard discovery.

## Rider experience

- **Join route** keeps the route line and GPS position visible during an initial parking-lot departure. Near the start, the app suppresses automatic requests until two consecutive reliable tracking fixes or a reliable position more than 150 m plus reported accuracy from the route origin. This initial threshold is experimental.
- **Off route** and **Wrong way** replace the next-turn bar while preserving the route drawing. The rider marker follows the GPS fix. Turn and arrival estimates are withheld until guidance returns. A stale location or arrival still uses a dedicated screen.
- **Automatic rerouting** defaults to off. When enabled, MapKit can use the current location and original destination to calculate new driving directions. This requires connectivity. Losing internet leaves the previous route intact. The app can show **Route unavailable** without knowing which network or service caused the failure.
- A request needs at least three distinct off-route fixes spanning five seconds. Wrong-way evidence needs four fixes over ten seconds and additional displacement. Fixes must be at most five seconds old with accuracy of 25 m or better. The app allows one calculation at a time, spaces starts by at least 30 seconds and cancels after ten seconds.
- A replacement must track the current fix while the old route is still off course. The renderer switches on its existing queue without restarting projection. A foreground retry uses the active route and original deadline. Rejoining the planned route or stopping cancels outstanding work.

## Validation

Run from the NAV-5 worktree with Xcode selected.

```sh
swift build --product Nav4Probe
swift build --product VideoInspector
python3 Tools/verify_nav4.py --scenario reroute
python3 Tools/verify_nav4.py
```

The additional 14-second Mac scenario moves synthetic fixes onto a parallel path, attempts an unsuitable route, accepts a matching route and requires continued frame delivery and resumed tracking on one connection. It exercises the stream directly. Separate provider tests cover automatic requests, throttling, cancellation and late responses.

The simulator check uses synthetic pairing data. Real QR scanning, MapKit availability while connected to the bike Wi-Fi, locked rerouting and threshold tuning still need device testing. Report only the status, requests and routes applied, plus whether the map stayed visible. Omit QR codes, network names, route images and locations.
