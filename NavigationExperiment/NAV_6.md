# NAV-6 · Offline streets

Open [Nav6.xcodeproj](Nav6.xcodeproj), choose the Nav6 scheme and use your signing team. The separate app identifier keeps Nav 5 installed. Live projection uses the same Hotspot Configuration and Access WiFi Information capabilities as [Nav 5](NAV_5.md).

## Try the fictional district

Tap **Preview offline streets** on the empty ride planner. Play, pause, scrub or toggle daylight. The Harbor District route is synthetic. It needs no QR code, location permission, bike or map service. Its streets are never substituted for live streets.

## Prepare US streets before connecting

1. While online, choose a live route and open **Send route to bike → Offline streets → Download US streets**. Wait for the ready and saved counts. Only saved areas can be reused after closing the sheet.
2. For a cache check, close and reopen the sheet on the same route and choose **Use saved streets only**. This mode skips Census requests, including after rerouting. MapKit search and route calculation still need connectivity.
3. Pair and start a stationary test. Check nearby streets and labels, then lock the phone and check that guidance keeps updating. For an accepted reroute, the app checks saved areas first and requests missing areas only if download mode was selected. A failed download leaves guidance running.
4. After stopping, use **Turn off streets** to return to route-only or imported geometry. **Clear saved streets** removes downloaded areas. Verify that saved-only mode then reports no coverage.

Downloads use the [US Census Bureau TIGERweb Transportation service](https://tigerweb.geo.census.gov/arcgis/rest/services/TIGERweb/Transportation/MapServer) for primary, secondary and local roads. This is optional. Requests disclose approximate areas in route order and the device's network address to the service. Even without a destination name or exact GPS track, those areas can reveal where you plan to travel. Saved geometry can also identify places. The cache uses iOS file protection after first unlock, excludes backups, and allows reuse for seven days. Expired files are removed on access or cleanup. The system may evict files sooner.

The planner targets the contiguous US and prepares at most eight 0.02-degree grid cells from the start of each route, including nearby areas. It limits street data to 8 MiB per preparation and 32 MiB on disk. Long routes may have coverage only at the beginning. There is no rolling download as the bike moves. Missing or incomplete data can leave gaps. Streets provide context only and can differ from the calculated route.

## Add your own roads

Choose a live route, then **Send route to bike → Import your own streets → Import road layer**. Select a small local file covering the route before switching Wi-Fi. Files stored in cloud services may need downloading first. The app keeps the layer in memory while the projection sheet is open. Remove it there or close the sheet to discard it. No file path or imported geometry is sent to a mapping provider. Street names and artwork are visible on the paired dashboard.

Use GeoJSON or JSON up to 4 MiB. Supply a FeatureCollection of LineString features with longitude and latitude in degrees. Optional properties are a road name and a class of major, local or minor. For example, a single fictional road could be represented as follows.

```json
{"type":"FeatureCollection","features":[{"type":"Feature","properties":{"name":"Alder Lane","class":"local"},"geometry":{"type":"LineString","coordinates":[[0,0],[0,0.002]]}}]}
```

Use data you own or can display without additional credits. This version provides no attribution field. The importer limits the layer to 10,000 features, 50,000 positions and 500,000 index entries. Empty or invalid layers are rejected. The renderer falls back to route-only guidance outside coverage or when the local query exceeds its limits, including 2,000 visible segments. Roads supply visual context only. The selected route and rerouting provider still determine directions. Imported layers and automatic coverage are mutually exclusive.

## Data sources

The fictional preview and manual import work without TIGERweb. Before bundling an OpenStreetMap extract, review [data licensing and attribution](https://www.openstreetmap.org/copyright) and the [attribution guidelines](https://osmfoundation.org/wiki/Licence/Attribution_Guidelines). Plan for visible attribution, license access and any applicable database redistribution obligations. The [standard tile server policy](https://operations.osmfoundation.org/policies/tiles/) prohibits bulk downloading tiles for offline use. Evaluate licensed regional vector extracts separately. No tile server is contacted by the street renderer.

## Mac verification

```sh
swift run Nav6Preview
swift build --product Nav4Probe
swift build --product VideoInspector
python3 Tools/verify_nav4.py --scenario streets
python3 Tools/verify_nav4.py --scenario stationary
python3 Tools/verify_nav4.py --scenario gps
python3 Tools/verify_nav4.py --scenario reroute
```

The preview writes fictional GeoJSON and sample PNGs under `build/Nav6Preview` and checks 172 full-size dashboard frames. The loopback runs the same synthetic ride twice, first without streets and then with a dense street fixture. It checks video decoding, route progress, movement and lateral image contrast against the control. These checks cannot establish individual label readability, actual geographic coverage, locked iPhone performance or dashboard behavior.

The stationary check feeds repeated identical fixes for seven seconds. It requires street detail, sustained video delivery and at most four redraws. It measures rendering work, not battery usage. The GPS check separately verifies that a stale fix changes the display and recovery clears the warning. For an optional live network check, run `swift run Nav6Coverage --public-sample`. This sends only a fixed San Francisco grid area to TIGERweb.
