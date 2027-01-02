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
