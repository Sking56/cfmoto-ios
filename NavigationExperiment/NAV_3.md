# NAV-3 heading-up route preview

This experiment draws the selected route without surrounding streets. The route is synthetic and the playback runs entirely on the Mac. No location permission, phone installation, network connection or motorcycle is required.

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

The marker represents a route match and does not independently verify which street the rider is on. Parallel streets and intersections remain potential sources of error. This preview is for design evaluation only. NAV-3F will require integrating live fixes, heading and geometry into the phone stream and testing the decoded output separately. The [NAV-2E walking test](NAV_2E.md) remains available.
