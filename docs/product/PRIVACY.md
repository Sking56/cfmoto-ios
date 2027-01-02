# Privacy

Use a trusted network and your own parked dashboard. Full-display sharing can show notifications, destinations and other apps. Close sensitive content before starting. The app sends no audio and saves no recording. Use the iOS sharing indicator to stop at any time.

## Motorcycle

Camera access is used for local QR scanning. The app keeps pairing data in memory. iOS may retain a Wi-Fi configuration after joining. Stop ends projection without forgetting that profile.

**Mirror Display to Bike** uses the system sharing picker. EasyConnect video is unencrypted at the application layer. The dashboard is not cryptographically authenticated. Matching Wi-Fi, the discovered service and the resolved address reduces accidental redirection but cannot prove who controls the receiver.

**Settings → Retry once if disconnected** defaults to off. Normal sharing has no app timer. Watch the active status and explicitly tap **Stop** when finished. When enabled, screen sharing may continue through a network interruption for up to 20 seconds of recovery. Video may resume without another prompt under the existing consent. Use Stop or the system sharing indicator to cancel. A new sharing session requires consent.

## Diagnostics

The last attempt's summary stays in app memory until cleared, replaced or the process exits. It includes performance counters, rates, timing, recovery counts, thermal levels and app-defined states and errors. It excludes screen images, destinations, network names, addresses, QR data, tokens and raw error messages. After teardown, open **Settings → Mirroring diagnostics**. **Export Diagnostics** opens a read-only preview. Schema version 1 includes up to 26 original allowed fields plus `schemaVersion`. Absent optional fields are omitted. It has no absolute timestamps or private payloads. **Done** closes the preview. **Share JSON** opens the system share sheet only when selected. **Clear Diagnostics** removes the in-memory report and does not remove external copies. No external sending is required.

## Mac receiver

The separate [LAN receiver](../engineering/CAPTURE_RECEIVER.md) uses a temporary code and certificate-pinned TLS. The optional live preview shows decoded frames on the Mac. Keep the code and preview private. The metadata-only capture mode does not transmit screen content.

## Ride Display experiment

The separate NAV-13 app uses Apple Maps for destination searches, the phone's result map and route requests. Approximate result distances are calculated on the phone using a recent location when available. Browsing pins does not request routes. With Live maps enabled, nearby map areas can be sent to OpenFreeMap and cached locally. Recents require opt-in. Home, Work and saved places are kept locally until cleared. The navigation report exports aggregate measurements only when you share it. See [Ride Display](../../NavigationExperiment/NAV_13.md) for mode and sharing controls.

In [NAV-14](../../NavigationExperiment/NAV_14.md), selecting a nearby category sends that search and an area centered on the phone to Apple Maps. **Search this area** uses the chosen map center. Sorting by distance happens locally. Panning can load Apple Maps imagery but does not submit another place search.

In [NAV-15](../../NavigationExperiment/NAV_15.md), typed searches can send Apple Maps a nearby region based on a recent authorized foreground fix. **Search this area** sends the selected viewport. Trip stops stay in memory, subject to the separate saved places and recents choices. Each new leg sends the current origin and next stop to Apple Maps, including during active locked projection. Encoder diagnostics display only recognized reasons, operations and numeric status codes.

[NAV-16](../../NavigationExperiment/NAV_16.md) saves named trips only on request. The library holds stop names, subtitles, coordinates and order in a local directory excluded from backup, protected on iOS until first unlock after restart. Loading a trip does not request directions. Previewing or navigating a leg sends its endpoints to Apple Maps. Deleting a trip leaves separately saved places, optional recents and any working copy alone.
