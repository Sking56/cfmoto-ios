# NAV-13 • Ride Display

This experimental app brings native navigation and full-display mirroring into one installation. The original OpenCFMoto and NAV-12 schemes remain separate. NAV-13 uses its own bundle identifier and starts with fresh settings.

## Install and choose a mode

Open `NavigationExperiment/Nav13.xcodeproj`, select Nav13 and choose a local signing team with the Wi-Fi capabilities. Build for the phone. Configure the phone while parked.

- **Navigation** draws the dashboard from GPS and map data. Start a map with no destination, or select a route first. The phone can lock after projection starts. Live maps require opt-in and can use cellular data. See the [map controls and route flow](NAV_12.md).
- **Phone mirror** sends the entire display, potentially including notifications and other apps. Keep the phone unlocked. The iOS screen sharing prompt applies only to mirroring.

Scan the dashboard QR in either mode. A validated pairing remains in app memory across mode changes. Each mode checks the connection separately and requires its own consent. Stop the current session and wait for cleanup before returning Home. Returning Home ends the current planning workspace. The app never starts a projection merely because you switched modes.

To change dashboards when an app-owned network prevents a rescan, use the removal control in Phone mirror. Removing a network can disconnect Wi-Fi. Quitting clears the in-memory pairing. iOS can retain joined networks.

## Compare search results

Switch between **List** and **Map** to compare numbered results. Tap a pin to inspect a name and address. Use the arrows for overlapping pins and **Choose destination** to route to that exact place. Tapping a list result selects it immediately. Both views use the same search response.

Distances are approximate straight-line measurements in the selected units. Without a recent fix, **Show distances from my location** offers a one-time location lookup. You can still compare addresses without sharing location. Apple Maps needs connectivity for street detail. Driving distances appear with route choices.

## Diagnostics

In Navigation, open the dashboard panel and choose **Projection diagnostics** during a ride or after stopping, before leaving the planner. **Share performance summary** prepares JSON in memory for a destination you choose. The summary contains aggregate counts and rates, timing gaps, retry counts, peak thermal state and battery change when available. It excludes locations, saved places, route names, network identifiers, credentials and screen content. Battery change is measured in percentage points and can include charging. Background and protected-data observations alone cannot certify a locked phone.

## Combined device acceptance

One brief parked check at a major build boundary covers the changes that the Mac cannot verify.

1. Start native map projection, lock and unlock, add guidance and end it. Confirm the map remains. Stop projection.
2. Return Home and open Phone mirror. Confirm the pairing is available and no content is shared until you approve it. Cancel once. Then start, stop via iOS and wait for the sharing indicator to disappear.
3. Return to Navigation and start the map again. Verify that the dashboard has one live session, the phone remains responsive and the prior session stays stopped.

If a step fails, record the mode and visible error. No routine counter reports are needed. A long idle bike run is unnecessary. Earlier locked-device results apply to their own builds. NAV-13 device behavior and power consumption remain unverified.
