# NAV-16 • Reusable trips and detours

Open `NavigationExperiment/Nav16.xcodeproj` and select the Nav16 scheme. Ride 16 installs separately from Ride 15. Existing pairing, saved places and permissions do not transfer automatically.

## Plan while parked

1. Add destinations to the planner. **Make first stop** places a destination at the front of an inactive trip. Up to eight stops fit in a trip.
2. Clear the search field and open **Trip library**. Name and save the plan. Only an explicit save writes a trip to the library. You can store up to twelve plans.
3. Reopen the library to inspect, load or delete a plan. Loading replaces the current inactive queue after confirmation. It leaves the dashboard alone. Preview the first leg to get fresh directions. Editing the queue does not change the saved copy.
4. Dashboard setup shows pairing state, location authorization, projection mode and the first destination for guidance. QR pairing alone does not establish a working dashboard connection. The existing start flow checks the connection.

## Change a ride while parked

- To visit a new place before your current destination, choose the new place, check the route and tap **Visit before**. The planner keeps the original stops and inserts the detour only after the stream accepts the change. On arrival it requests a new route to the previous destination.
- To keep your current leg, **Insert after current stop** places the new stop before later stops. **Add stop to ride** appends it at the end. For a single remaining destination, appending already places the stop next.
- The active trip must end before loading a saved plan. Ending guidance clears the working queue and keeps the map. Saved trips stay available until deleted.

## Alpha candidate checks

Target the next combined alpha candidate after NAV-16 stabilization. Check a clean installation, location permission handling, saved trip reload and deletion, and the NAV-15 search and map-return regressions. Verify a locked next-leg transition and a detour on the 450NK during normal use. Mac loopback exercises transport and synthetic arrivals, but cannot verify a locked phone or live directions. Keep any unresolved items in the release notes. No extended parked bike test is required for this increment.
