# NAV-7 · Offline renderer comparison

The two probes use one fixed public San Francisco tile. Neither changes NAV-6, requests the rider's route, connects to a motorcycle or provides directions. GPS in the iPhone probe only counts location deliveries during the background experiment. Its camera rotates over the same sample regardless of your actual position.

## Provider decision

- [OpenFreeMap](https://openfreemap.org/) supplies OpenMapTiles vector data without an API key. Its offline policy permits a user-initiated download up to 3,000 tiles and 50 MB, with up to four parallel requests and a unique app user agent. This probe requests TileJSON and one tile serially, then reuses the local file. Review the policy again before building a route downloader, especially unattended expansion after a reroute.
- [Protomaps](https://docs.protomaps.com/basemaps/downloads) offers downloadable PMTiles basemaps for preparing regional extracts. This would move the download and hosting work to a separate packaging workflow. The schema differs from OpenMapTiles.
- [Geofabrik](https://download.geofabrik.de/north-america/us/california/norcal.html) distributes raw OSM regional extracts. They need preprocessing into tiles or a spatial index. [MapTiler Data](https://www.maptiler.com/data/pricing/) offers commercial offline datasets.
- The [public OpenStreetMap raster service](https://operations.osmfoundation.org/policies/tiles/) prohibits offline prefetch. These probes never use it.

Attribution for the sample is [OpenFreeMap](https://openfreemap.org/) © [OpenMapTiles](https://openmaptiles.org/) Data from [OpenStreetMap](https://www.openstreetmap.org/copyright). Generated files stay under ignored build/Nav7. Review licensing and attribution before distributing any converted dataset.

## Prepare once per checkout

From the repository root on a Mac with Xcode and Python 3, run the following before building the Nav7 scheme. The first command accesses the provider only on a cache miss. Xcode separately resolves [MapLibre Native](https://github.com/maplibre/maplibre-gl-native-distribution) 7.2.0.

```sh
python3 Tools/Nav7Provider.py --download
python3 Tools/Nav7Vector.py
python3 -m unittest discover -s Tests -p 'test_nav7*.py'
swift run Nav7Preview
```

The converter outputs transportation lines and counts features in selected other layers. Buildings, parks and water are not drawn yet. Name matching is conservative. The Mac preview checks 36 headings with the NAV-6 renderer, writes build/Nav7/preview.png and reports a median elapsed time for projection and drawing. Its maneuver is synthetic. These times cannot be compared directly to simulator or iPhone snapshot times.

## Locked iPhone check

1. Open [Nav7.xcodeproj](Nav7.xcodeproj), choose your team for Nav7 and install. Launch from the Home Screen without a debugger. No bike, Mac receiver or QR is needed.
2. Tap **Start**, allow location while using the app, and confirm streets rotate and foreground successes rise for about 10 seconds.
3. Lock for 60 seconds without waking the phone. Unlock, return and tap **Stop**. Record successes and failures for each state, skipped ticks, location fix count and any error. Report if iOS terminated the app.
4. Compare background and protected-data-unavailable counts with the locked interval. Protected data availability is a proxy. A callback crossing states counts as inactive. A foreground-only result can reflect suspension or rendering restrictions. Keep this distinction when interpreting the test.

The probe requests one 800 × 400 snapshot each second, with one in flight. It checks dimensions and samples the map interior for street contrast. These checks cannot certify correct geography or prove continuous frame delivery. Stop ends location updates. The three-minute deadline is evaluated on the next execution tick, including after suspension. The simulator-only Debug argument `-previewMapLibre` exercises foreground rendering without requesting location.

## First iPhone observation

The rider reported these counts on the iPhone 17 Pro running iOS 27.0.1.

| State | Success | Failure |
| --- | ---: | ---: |
| Foreground | 22 | 0 |
| Background | 0 | 38 |
| Protected data unavailable | 0 | 0 |
| Inactive or crossing states | 5 | 0 |

Background callbacks completed, but no background image passed validation. The probe combines SDK errors, absent or incorrectly sized images and insufficient street contrast into one failure count. Subsequent successes and Stop overwrite the message. The protected-data bucket had no observations, so it cannot establish lock duration. Keep MapLibre snapshots out of the locked projection path pending contrary evidence. The next comparison is the same offline sample with the existing CPU renderer on device.

## NAV-7D through NAV-7G · Native app

Open [Nav7Native.xcodeproj](Nav7Native.xcodeproj) for the separate native app. It uses the existing Core Graphics dashboard renderer and has a separate bundle identifier from both Nav 6 and the MapLibre test. The project requires the ignored public sample. On a fresh checkout, run `python3 Tools/Nav7Provider.py --download` once from the repository root. No MapLibre dependency or Python conversion is required by the native app.

### Locked test without a bike

1. Select the Nav7Native scheme, set your signing team and install on the phone. Launch **Nav 7 Native** from the Home Screen without a debugger.
2. On the empty planner tap **Test locked map rendering**. Enable **Location updates while locked** before tapping **Start**. Allow location while using the app. This test counts location deliveries and discards coordinates. The rotating map always uses the bundled San Francisco sample.
3. Verify the image turns and the foreground count rises for about ten seconds. Lock the phone for one minute without waking it. Unlock, return and tap **Stop**. The three-minute deadline is checked again on resume. Dismissing the sheet also stops location updates.
4. Record foreground, background and protected-data successes and failures, skipped ticks, longest gap, peak thermal state and any retained failure code. Report whether the phone stayed locked. A transition between states counts as inactive. Protected data availability is only an indirect signal. A zero count in that row alone cannot establish failure.
5. The target is five renders per second with preview updates about once a second. Success requires a projected road, matching road colors and an 800 × 400 frame. The longest gap measures time between successful completions and excludes a final stall without a subsequent success. These counts cannot establish battery drain, route accuracy or dashboard delivery.

### Preparing a real route

With internet access, plan a live route, open **Send route to bike → Offline streets → Download route map** and wait for the saved count before switching Wi-Fi. Reopen the same sheet and choose **Use saved streets only** to check persistence. **Clear saved streets** deletes the vector cache. Imported road files remain an alternative.

OpenFreeMap receives the device network address and approximate route areas in download order. These can identify travel plans. Only the explicit download button initiates provider requests. Accepted reroutes use cached areas only. MapKit search, routing and rerouting can still require internet access. The bundled sample is never substituted for a live route.

Coverage is limited to the first eight zoom-14 tiles near the route, with neighbors included. Large or dense routes can have gaps. Each request is serial, redirects are rejected, and decoded payloads are capped at 4 MiB per tile. A preparation caps raw data and converted GeoJSON at 8 MiB each. The separate 32 MiB file cache permits reuse for seven days and can be evicted sooner. The native renderer handles roads, buildings, parks and water and prioritizes larger roads when crowded. Road labels require an unambiguous match. Map features are visual context only.

### Mac validation

```sh
swift run Nav7Preview --native
swift build --product Nav4Probe
swift build --product VideoInspector
python3 Tools/verify_nav4.py --scenario vector
python3 Tools/verify_nav4.py --scenario stationary
python3 Tools/verify_nav4.py --scenario reroute
```

The first command uses the local sample and writes build/Nav7/native.png. The optional `swift run Nav7Preview --fetch-public-sample` fetches the same fixed public tile via the Swift provider. The vector loopback overlays a synthetic route and checks decoded movement and lateral image contrast. The stationary and reroute scenarios are separate synthetic regression checks.

### Native iPhone observation

The rider reported 495 successful frames and zero failures on the iPhone 17 Pro. The longest interval between successful frames was 0.25 seconds. Location delivered 98 fixes. Current and peak thermal states were nominal.

| Probe state | Successes | Failures | Skipped ticks |
| --- | ---: | ---: | ---: |
| Foreground | 93 | 0 | 1 |
| Background | 0 | 0 | 0 |
| Protected data unavailable | 397 | 0 | 0 |
| Inactive or transition | 5 | 0 | 0 |

The probe checks protected-data availability before scene phase, so frames in that category do not also increment Background. The final available reading reflects the state when viewed. The 397 successful frames support native rendering during lock. Exact continuous lock time, battery use and live delivery of this map to the bike remain unmeasured.

## Follow-up bike observation

The rider subsequently confirmed that NAV-7 Native projection worked on the 2024 CFMoto 450NK with the iPhone locked. The report did not measure duration, power consumption or transitions across saved map areas. NAV-8 uses a separate build and needs its own hardware check.
