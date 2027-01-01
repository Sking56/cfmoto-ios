# NAV-1D ride planner

Open [Nav1.xcodeproj](Nav1.xcodeproj) in the NAV-1 checkout. The Nav1 scheme builds a separate iOS 27 app with bundle ID `org.opencfmoto.nav1`. It uses [NavPlanning](NAV_1.md) and PlannerState. No receiver or motorcycle is required. For device installation, choose a team in Signing & Capabilities and use a unique bundle ID if needed. Leave the NAV-0 walking test running on its own until it finishes.

## Try a sample

1. Choose **Try sample destinations**. The header switches to Demo. Sample searches and routes use fixed data. The Apple basemap can still load over the network.
2. Pick a sample destination. Pan, zoom and recenter the map. Compare both route choices, including travel time, miles and arrival time. Select a route from the list or by tapping its line.
3. **Start Ride · Steps preview** shows static instructions. **End preview** clears the selection. Samples are fictional and unsuitable for travel. This app offers no guidance, rerouting, background tracking or dashboard projection.

## Test real destinations

Switch to Live. Apple Maps receives search text after a short pause. Choose a destination to request a single current location for driving directions. The origin and destination are sent to Apple Maps. No route history is written by the app. Test denial and retry, cancellation, a place name, an address and an unavailable route. A single route is a valid response. Use a working internet connection. Report the outcome without sending personal locations or screenshots of private routes.

## Development checks

From the branch root, run `swift test --filter 'NavPlanningTests|PlannerStateTests'`. The tests use injected services and synthetic data. In a Debug simulator build, launch with `-sampleRoute` to open the first demo route. No such launch override is enabled on a physical device.
