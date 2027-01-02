# Ride Display Alpha 2

Version 0.2.0, build 2. This is a local device-test candidate for iOS 27 and newer. It combines navigation and phone mirroring. It does not establish compatibility with other dashboards.

## Install

1. Open [Alpha2.xcodeproj](Alpha2.xcodeproj) and select the **Alpha2** scheme and your iPhone.
2. Choose your development team under Signing & Capabilities. Keep Hotspot Configuration and Access Wi-Fi Information enabled. If your team needs a unique bundle identifier, change it locally.
3. Run from Xcode. **Ride Alpha 2** installs separately from Ride 16. Pairing, permissions, saved trips and preferences start fresh. The project uses local packages and needs no sample tile download.

## Choose a mode while parked

**Navigation** draws the map and directions on the phone and sends dashboard video. Start with **Set up dashboard** for a moving map, or select a destination and preview a route first. Use **Scan QR** and check for **Dashboard QR scanned**. Join the dashboard Wi-Fi if necessary. A no-internet warning is expected. Stay connected. Under **Map detail**, enable **Live maps** or select an available saved area. Enable position sharing and start projection. Starting checks the Wi-Fi and dashboard. The QR indicator confirms only that the code was read.

Navigation can continue while the phone is locked. Live map detail and Apple Maps directions can require cellular service. **End guidance** clears the current trip and keeps the map. **Stop projection** ends the connection. Return Home to choose the other mode. Your working stop queue survives a trip back to Home during the app session. Use **Trip library** to save a copy before quitting.

For a detour, preview another destination and choose **Visit before**. The original destination stays queued. **Add to end of trip** leaves the current leg unchanged. See [trip planning](NAV_16.md) for library limits and the underlying navigation behavior.

**Phone mirror** shares your entire display, including visible notifications. Keep the phone unlocked. Locking ends screen capture. Use the system stop control or the app's Stop button.

Use only a trusted dashboard. EasyConnect video is unencrypted at the application layer and the receiver is unauthenticated. Review [privacy](../docs/product/PRIVACY.md) before projecting.

## Acceptance checklist

- On a fresh phone install, confirm camera and location permission handling, QR feedback, Wi-Fi join and manual restart. Verify each mode separately.
- Save a two-stop trip, relaunch, reload it and confirm the order. Delete the saved copy and confirm the working queue is unchanged.
- Confirm nearby search and **Search this area** keep the selected neighborhood. Start guidance and end it. The map should continue updating.
- During normal use, check a locked transition to the next stop and a detour back to the original route. Plan while parked and check the outcome after stopping. No extended parked endurance run is requested.
- If projection stops unexpectedly, note only **Dashboard failure** and **Encoder detail** if present. Omit QR codes, network details and destinations.

The owner reported that the NAV-15 fixes appeared to work. This is preliminary field evidence for the prior build. The Alpha 2 device checklist and locked multi-stop behavior remain unverified. The Mac loopback scenarios use simulated positions and supplied routes.
