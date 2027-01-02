# NAV-6 · Offline streets

Open [Nav6.xcodeproj](Nav6.xcodeproj), choose the Nav6 scheme and use your signing team. The separate app identifier keeps Nav 5 installed. Live projection uses the same Hotspot Configuration and Access WiFi Information capabilities as [Nav 5](NAV_5.md).

## Try the fictional district

Tap **Preview offline streets** on the empty ride planner. Play, pause, scrub or toggle daylight. The Harbor District route is synthetic. It needs no QR code, location permission, bike or map service. Its streets are never substituted for live streets.

## Add your own roads

Choose a live route, then **Send route to bike → Offline streets → Import road layer**. Select a small local file covering the route before switching Wi-Fi. Files stored in cloud services may need downloading first. The app keeps the layer in memory while the projection sheet is open. Remove it there or close the sheet to discard it. No file path or imported geometry is sent to a mapping provider. Street names and artwork are visible on the paired dashboard.

Use GeoJSON or JSON up to 4 MiB. Supply a FeatureCollection of LineString features with longitude and latitude in degrees. Optional properties are a road name and a class of major, local or minor. For example, a single fictional road could be represented as follows.

```json
{"type":"FeatureCollection","features":[{"type":"Feature","properties":{"name":"Alder Lane","class":"local"},"geometry":{"type":"LineString","coordinates":[[0,0],[0,0.002]]}}]}
```

Use data you own or can display without additional credits. This version provides no attribution field. The importer limits the layer to 10,000 features, 50,000 positions and 500,000 index entries. Empty or invalid layers are rejected. The renderer falls back to route-only guidance outside coverage or when the local query exceeds its limits, including 2,000 visible segments. Roads supply visual context only. The selected route and rerouting provider still determine directions. The app does not automatically download streets or provide offline route calculation.

## Data sources

The current build uses fictional fixtures and user-selected files. Before bundling an OpenStreetMap extract, review [data licensing and attribution](https://www.openstreetmap.org/copyright) and the [attribution guidelines](https://osmfoundation.org/wiki/Licence/Attribution_Guidelines). Plan for visible attribution, license access and any applicable database redistribution obligations. The [standard tile server policy](https://operations.osmfoundation.org/policies/tiles/) prohibits bulk downloading tiles for offline use. Evaluate licensed regional vector extracts separately. No tile server is contacted by the street renderer.

## Mac verification

```sh
swift run Nav6Preview
swift build --product Nav4Probe
swift build --product VideoInspector
python3 Tools/verify_nav4.py --scenario streets
```

The preview writes fictional GeoJSON and sample PNGs under `build/Nav6Preview` and checks 172 full-size dashboard frames. The loopback runs the same synthetic ride twice, first without streets and then with a dense street fixture. It checks video decoding, route progress, movement and lateral image contrast against the control. These checks cannot establish individual label readability, actual geographic coverage, locked iPhone performance or dashboard behavior.
