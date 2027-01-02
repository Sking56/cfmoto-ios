# NAV-14 • Finding a stop

Open `NavigationExperiment/Nav14.xcodeproj` and choose the Nav14 scheme. This separate experimental installation uses a new bundle identifier. Use your own signing team. [Ride Display](NAV_13.md) covers pairing, projection, consent and switching modes.

## Find a destination while parked

- With an empty search field, tap Fuel, Parking, Coffee or Food. A one-time location lookup supplies the center for an Apple Maps search. If permission is denied, you can still type an address or business name.
- Type a query for a normal search. When distances are available, use **Best match** to choose **Nearest first**. Both the list and numbered map pins follow the chosen order. Distances are measured in a straight line from the phone. Route choices show driving distances.
- On the Map tab, pan to a different neighborhood and tap **Search this area**. Panning alone does not resubmit the query. MapKit uses the center as a search hint and can return places beyond the visible bounds. **Clear area** reruns the query without that hint. Editing the query also clears the hint.
- Tap a list row to route immediately, or inspect a pin and tap **Choose destination**. During projection, apply the route from the planner when ready. Browsing results leaves active guidance alone.

## Validation boundary

Use **Advanced tools → Use sample destinations** for a local comparison of list and map, including overlapping names or close distances where present. Demo locations are synthetic. Nearby search and search by area require live planning. The phone supplies Apple Maps with the query and requested area. The app keeps the search center in memory and excludes it from ride reports. Location access for active projection is separate.

Automated tests cover stale responses, selection and retry, area clearing, demo isolation, ties, distant locations across the date line and places with matching names. Live provider ranking and device permission prompts require a phone check. These search changes do not require a separate motorcycle metrics run.

## 450NK field report

Ending guidance to return to the map stopped one stream with dashboard failure `encoderFailed`. The phone did not expose the underlying encoder reason. Typed searches also returned distant results, and Search this area jumped back to the previous neighborhood. [NAV-15](NAV_15.md) addresses search scope and adds bounded encoder recovery and diagnostics. The original encoder failure still needs device confirmation.
