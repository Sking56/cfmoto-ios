# NAV-9 · Live map detail

[Nav9](Nav9.xcodeproj) installs separately from [NAV-8E](NAV_8.md) and has its own map cache. A clean checkout still needs the public sample for the separate native rendering probe. Run `python3 Tools/Nav7Provider.py --download` once from the checkout root if that build fixture is missing.

## Parked cellular check

1. Select your signing team for Nav9, install it, then open it from the Home Screen. Select a nearby route and choose **Send route to bike**.
2. Under **Map detail**, turn on **Live maps** and confirm. Skip **Offline options**. The app remembers this choice. The first run on a fresh installation is the clearest test of cellular loading.
3. Join the bike Wi-Fi with cellular data available. Start a one-minute projection. Check whether nearby roads appear without manual preparation. Lock the phone for about 30 seconds once guidance starts, then unlock it and allow the test to finish.
4. Check **Live areas saved**, **Cellular tile transfers**, **With map detail**, **Route only**, **Longest video write gap** and **Longest sampled send gap**. Note whether the dashboard remained responsive and the final status. No locations, QR, network names or screenshots are needed.
5. An optional second session in the same place can reuse saved areas. Zero transfers can be normal on a cache hit. A nearby tile boundary, expiry or eviction may trigger more requests.

A positive cellular count indicates that URLSession reported cellular use for a successful tile transfer. A zero count alone cannot establish which path iOS chose. A transfer can finish before the tile is validated and saved. The longest video write gap measures elapsed time between consecutive successful video write callbacks within each connection. The sampled gap uses periodic UI counters. Neither measures dashboard decoding or time after the last write.

## Behavior and limits

- Dashboard connections stay on Wi-Fi. HTTPS map requests allow cellular and avoid constrained paths. iOS selects the internet path. No request forces a cellular connection or changes system routing.
- Live maps start off. When enabled, an active projection with a usable GPS fix reads saved data, then requests missing areas in a center-first three-by-three window. The first successful store can update the map while the remaining tiles load. The plan follows GPS tile changes, including after a reroute.
- A failed window gets one retry after two seconds. Guidance continues with available detail or the route alone. A later tile change can trigger another window. A ride allows up to 32 tile attempts with a 36 MiB application response budget. The budget reserves space for provider metadata and failed requests. Network overhead and carrier accounting can differ.
- [OpenFreeMap](https://openfreemap.org/) receives approximate map areas and the network address, potentially while locked. Saved tiles can indicate places visited. The cache uses the existing 32 MiB cap and seven-day expiry. **Offline options** allows manual preparation, saved areas only and removal. Selecting either offline mode disables live requests. MapKit route planning and rerouting are separate.
- Physical simultaneous cellular access, dashboard continuity and locked operation require a phone and bike check. A stationary run can fill the cache before lock and cannot prove new transfers occurred while locked.

## 450NK field report

The rider confirmed that surrounding map detail appeared without a manual download and the dashboard continued working while the iPhone was locked. The parked functional test passed. The cellular transfer counter was not checked, so the internet path and timing of downloads relative to lock remain unknown.
