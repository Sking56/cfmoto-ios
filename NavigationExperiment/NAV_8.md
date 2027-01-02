# NAV-8 · Offline maps along a ride

The separate [Nav8 project](Nav8.xcodeproj) builds the route planner, native map test and motorcycle projection app. It uses a different bundle ID and cache from Nav 7 Native. On a fresh checkout run `python3 Tools/Nav7Provider.py --download` once from the repository root for the bundled public test tile. Select the Nav8 scheme and your signing team. The [NAV-7 native test](NAV_7.md) remains available on the empty planner.

## Prepare a route

1. While online, select a live route and open **Send route to bike**. Choose **Download route map**. The status shows how many planned areas have been saved. You can stop, retry a partial download or use saved areas only.
2. Check whether the entire planned set is available. **First part of route only** means the route exceeded the planner limit. A retry can fill missing tiles in this set. It does not extend a long route past the first 32 areas.
3. To verify persistence, close and reopen the sheet for the same route and select **Use saved areas only**. The saved count and size cover the entire app cache. **Remove saved areas** requires confirmation. Turning off automatic maps leaves saved files intact.
4. Join the bike Wi-Fi and start projection while parked. The dashboard follows the latest valid location using saved tiles. If the surrounding area has no map, route guidance continues. Returning to cached coverage restores detail. Reroutes only read saved map areas. MapKit search and rerouting can still need internet access.

## Implementation and limits

- **NAV-8A** prepares up to 32 zoom-14 route and nearby areas in travel order. The app checks disk before making serial requests, then verifies which entries survived eviction. When the rider changes tiles, the loader selects the current tile and up to eight neighbors. It prioritizes the center under an 8 MiB converted-data budget. A single preparation limits saved raw tile data to 28 MiB. This is bounded coverage, and dense tiles can leave gaps.
- **NAV-8B** adds contrasting major roads, distinct day and night palettes and label spacing for vector artwork. The native test checks road pixels against the same palette as the renderer.
- **NAV-8C** targets 200 ms between geometry updates in motion and 500 ms when stationary. Heading, speed, accuracy, fix expiry, map and route changes can trigger earlier updates. The video mailbox still receives offers every 100 ms. The standalone native test uses its own five-frame-per-second loop. Frame reuse alone cannot establish battery savings.
- **NAV-8D** shows preparation progress, partial coverage, retry, saved size and removal controls before pairing. Storage totals include valid cache file headers. Entries expire after seven days or may be evicted earlier under the 32 MiB storage cap.

Only a user-initiated download requests route areas from [OpenFreeMap](https://openfreemap.org/). Tile requests can reveal travel plans and the network address. Map credits are OpenFreeMap © [OpenMapTiles](https://openmaptiles.org/) Data from [OpenStreetMap](https://www.openstreetmap.org/copyright). Generated tiles and local signing settings stay out of Git.

## Validation

From the checkout root with the sample prepared, render the public sample, then run the synthetic dashboard checks.

```sh
swift run Nav7Preview --native
swift run Nav7Preview --native --day
swift build --product Nav4Probe
swift build --product VideoInspector
python3 Tools/verify_nav4.py --scenario vector
python3 Tools/verify_nav4.py --scenario stationary
python3 Tools/verify_nav4.py --scenario gps
python3 Tools/verify_nav4.py --scenario reroute
```

The vector check samples both sides of the map to avoid confusing a bright highway with daylight. The separate stationary check counts redraws and video frames. Synthetic cache tests cross the initial viewport, check missing and restored coverage, and exercise cancellation and eviction. Physical locked-screen projection and power use require a separate NAV-8 device test.
