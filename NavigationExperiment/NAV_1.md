# NAV-1 route planning

The NavPlanning Swift package library runs separately from the [NAV-0 walking test](README.md). Neither phone app links it yet. Keep the locked endurance result separate from the routing checks.

## Data flow

1. **NAV-1A** defines coordinates in degrees, distances in meters and durations in seconds. A route holds ordered geometry and steps, including notices and arrival steps without geometry. The simulator samples a polyline at fixed intervals after an optional stationary period. Its straight-line provider is only for offline testing.
2. **NAV-1B** uses `SearchSuggestions(searcher: MapKitDestinationSearch())`. Supply text and an optional nearby coordinate to `update(query:near:)`. After a 300 ms pause the adapter searches for addresses and points of interest. The region hints at nearby results. Blank input clears the list. Call `cancel()` on dismissal.
3. **NAV-1C** takes a caller-supplied origin and the selected destination. `RoutePlanner.calculate(from:to:)` asks MapKit for automobile directions and alternatives. A single result is valid. The first route is selected initially. Keep provider order, use `select(index:)` to change the selection, and call `clear()` when abandoning a destination. Older responses cannot replace newer choices.

MapKit requests can send search text and locations to Apple. This library never starts a location manager, saves route history, or sends instructions to the bike. No motorcycle-specific routing or live maneuver tracking is implemented.

## Offline verification

From the checkout root run

```sh
swift test --filter NavPlanningTests
```

The tests use synthetic destinations, local MapKit objects and simulated movement. They exercise late responses, cancellation, route selection, empty alternatives, stop intervals, turns, repeated vertices and arrival. They make no live search or directions requests.

## Next physical check

After the phone UI is connected, use a public landmark and a known origin. Check an address and a place name, clear the query during a pending search, then request directions. Verify the selected route ends near the landmark, review its distance and duration, switch alternatives if offered, and repeat without connectivity to check failure handling. Keep coordinates, addresses and search text out of test reports. Dashboard projection remains a separate milestone.
