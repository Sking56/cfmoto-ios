# NAV-10 · Continuous live maps

[Nav10](Nav10.xcodeproj) is a separate experimental app based on [NAV-9](NAV_9.md). It has its own settings and cache. On a fresh checkout, run `python3 Tools/Nav7Provider.py --download` once for the bundled public probe fixture if it is missing. This build fixture is independent of on-road maps.

## Behavior

- **NAV-10A** checks saved tiles before requesting missing detail. With usable speed and course, the plan looks ahead up to 45 seconds or 2.5 km. It prioritizes the current tile and nearby tiles along the route and can include up to four more distant tiles. If the planned route is distant or points the wrong way, the predictor follows course. Invalid motion or low speed selects the ordinary neighborhood. The plan refreshes on tile changes and reroutes, and can refresh every ten seconds within a tile. A prediction only affects loading priority.
- **NAV-10B** offers 12, 36 or 72 MiB of live map responses per rolling ten minutes within the current projection. The default is 36 MiB. A new projection starts a fresh allowance. The window uses ten-second buckets, so charges may persist up to ten extra seconds. Each request reserves room for a 4 MiB tile and 1 MiB of metadata. The provider releases unused space after receiving the response. A download can pause before the displayed limit to leave room for this reservation. Saved guidance stays available. The existing 32 MiB disk cache and seven-day expiry still apply.
- **NAV-10C** retries failures after 2, 4, 8, 16, 32 and then 60 seconds. A cellular path returning can trigger an earlier retry. Only a successful download establishes recovery. A budget pause waits for the allowance to replenish. Stopping projection cancels retries, requests and path monitoring. Projection transport reconnection is independent.
- **NAV-10D** runs deterministic synthetic rides using an in-memory provider, temporary cache and simulated clock. Tests cover crossing the former 32-request limit, rerouting, loss and return of service, cache hits and replenishing the budget. They make no real map requests.

The budget covers application response data for live tiles. Carrier totals can differ due to network overhead, compression and other services. Route search, rerouting and manual downloads are separate. Live maps are opt-in and can reveal approximate current and upcoming areas to OpenFreeMap, including while locked. No coordinates are included in the new counters.

## Validation

Run `swift test --filter 'PredictiveWindowTests|RollingMapBudgetTests|MapRecoveryTests|SimulatedRideTests'` from the repository root. The synthetic tests exercise the planner, budget, retry policy and loader. Actual cellular switching, background scheduling, route prediction while moving and simultaneous dashboard delivery still need hardware validation.

For a parked follow-up, choose a route, enable **Live maps**, leave **Map data per 10 min** at the default and start a short projection. Confirm map detail and dashboard response during lock. Check **Cellular tile transfers**, **Map retries** and **Map recoveries** before closing the sheet. Zero retries are normal with uninterrupted connectivity. A parked check cannot verify highway prediction.

## 450NK field result

The NAV-10 bike check passed. The rider confirmed that the dashboard worked as expected while the iPhone was locked. The phone reported nine cellular tile transfers and nine live areas saved during the projection session. Map retries and recoveries were both zero. The longest interval between completed video writes was 0.078 seconds (78 ms).

This confirms cellular map delivery alongside bike Wi-Fi projection during the session. The totals do not identify which transfers occurred while locked. The write interval measures sender callbacks, not display latency. Network outage recovery and highway prediction remain separate hardware checks.
