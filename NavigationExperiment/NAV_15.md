# NAV-15 • Trips and local search

Open `NavigationExperiment/Nav15.xcodeproj`, choose **Nav15** and select your signing team. **Ride 15** installs separately from Ride 14. Pairing and permissions may need setup again.

## Finding a place

- With location access enabled, type a place or business name. The planner prefers nearby results and keeps distant address matches available. Distances are straight-line estimates. Without an authorized recent fix, text search still works.
- Choose **Map**, pan or zoom, then tap **Search this area**. The planner uses the visible bounds, excludes matches outside them and restores that area even if it has no matches. Pan again or zoom out to expand it. **Search near me** uses the phone's location when available. **Clear area** removes the geographic preference for the current search. Editing the query starts a new local search.
- Choosing a result starts route planning. Searching or previewing alone leaves the dashboard unchanged.

## Planning a trip while parked

1. Choose a destination and tap **Add to trip**. Repeat for up to eight stops. Use the arrows to reorder stops, then **Preview first leg**. Check the stop order before starting. Route choices and estimates cover the selected leg.
2. Start dashboard guidance or add it to an existing map session. During guidance, **Add stop to ride** appends a stop. The current stop remains first. You can reorder future stops or skip the current one.
3. On arrival, the dashboard returns to the map. If another stop remains, the planner waits for a recent fix and requests directions to that stop using the trip's avoidance settings. If directions fail or take more than 20 seconds, use **Retry next leg** while parked.
4. Ending guidance clears the active trip and keeps the map. Stopping projection ends the session. The trip queue lives in memory. Saved places and optional recents have separate controls.

## Checking transitions

The Mac receiver exercises map → guidance → manual return → guidance → arrival using `python3 Tools/verify_nav4.py --scenario freedrive`. The `multistop` scenario supplies synthetic legs, checks two arrivals and verifies decoded video on one connection through the final map. It does not exercise live Apple directions or phone lock.

A dropped frame or certain transient VideoToolbox failures allow one fresh encoder attempt on the same pull, with a keyframe. At most three replacements are allowed in ten seconds. Invalid data and persistent failures still stop projection. Diagnostics can display a known reason or an operation and numeric status under **Encoder detail**.

For a short parked device check, start the map, add guidance, then end guidance. Confirm the map continues updating without reconnecting. If it stops, note **Dashboard failure** and **Encoder detail** only. No QR, addresses, screenshots or extended idle test are needed. Automatic advancement with real destinations while locked remains unverified.
