# NAV-1 route planning

The NavPlanning Swift package library runs separately from the [NAV-0 walking test](README.md). The separate [NAV-1D ride planner](NAV_1D.md) uses this library. Keep the locked endurance result separate from the routing checks.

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

## Phone validation

**Owner-reported pass for demo and live route planning.** On the iPhone, routing to a destination displayed estimated time, alternative routes and distances. Invalid addresses returned empty results as expected. The interactive map preview worked as expected.

Permission denial and retry, cancellation during a pending search and loss of connectivity remain unconfirmed on the phone. Empty search results do not exercise a failed directions request. Keep coordinates, addresses and search text out of test reports.

The next [NAV-2E integration checks](NAV_2.md#nav-2e-integration-checks) cover movement along a selected route and locked projection.
