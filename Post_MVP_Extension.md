# Post-MVP Navigation Extension
## Native Navigation Mode Using MapKit + Custom CFMoto TFT Renderer

**Recommended file:**

```text
docs/engineering/POST_MVP_NAVIGATION_EXTENSION.md
```

## 1. Purpose

This document defines a potential post-MVP extension for OpenCFMoto iOS.

The initial MVP focuses exclusively on:

```text
iPhone screen
      ↓
ScreenCaptureKit
      ↓
EasyConnect
      ↓
CFMoto 450NK TFT
```

After the mirroring MVP is complete and independently verified, the project may introduce a second projection mode:

**Native Navigation Mode**

Instead of mirroring Waze, Apple Maps, Google Maps, or another foreground application, OpenCFMoto iOS would become the navigation application itself.

The phone would use Apple MapKit and Core Location for:

- destination search;
- route calculation;
- route selection;
- current location;
- ETA;
- remaining distance;
- maneuver information.

A separate OpenCFMoto renderer would generate a motorcycle-optimized framebuffer for the CFMoto TFT.

Target architecture:

```text
              OpenCFMoto iOS
                    │
             Apple MapKit
                    │
        ┌───────────┴───────────┐
        │                       │
        ▼                       ▼
   Destination              MKDirections
      Search                     │
                                  ▼
                               MKRoute
                                  │
                                  ├─ route geometry
                                  ├─ ETA
                                  ├─ distance
                                  └─ route steps
                                       │
                              Core Location
                                       │
                                       ▼
                              Navigation Engine
                                       │
                                       ▼
                              Custom TFT Renderer
                                       │
                                       ▼
                                Video Pipeline
                                       │
                                       ▼
                                 EasyConnect
                                       │
                                       ▼
                                CFMoto 450NK
```

---

# 2. Motivation

The MVP mirroring architecture depends on the contents of the physical iPhone display.

Example:

```text
Waze
  ↓
iPhone display
  ↓
ScreenCaptureKit
  ↓
450NK
```

This presents an important limitation:

> If iOS stops rendering the foreground application's display because the device locks or sleeps, useful navigation frames may no longer be available to ScreenCaptureKit.

Native Navigation Mode removes the physical iPhone display from the projection pipeline.

Instead:

```text
iPhone locked
      │
      ▼
Core Location
      │
      ▼
Navigation State
      │
      ▼
Offscreen OpenCFMoto Renderer
      │
      ▼
450NK
```

The desired user experience becomes:

```text
Start navigation
      ↓
Begin CFMoto projection
      ↓
Lock iPhone
      ↓
Put phone in pocket
      ↓
Navigation continues on TFT
```

This behavior must be proven experimentally before becoming a supported product feature.

---

# 3. Relationship to MVP

This extension MUST NOT block or expand the initial mirroring MVP.

Development order:

```text
MVP
Screen mirroring
      ↓
EasyConnect proven
      ↓
450NK projection proven
      ↓
MVP released/validated
      ↓
Navigation feasibility experiments
      ↓
Native Navigation Mode
```

The following components should ideally be reusable from MVP:

```text
Pairing/
Network/
EasyConnect/
Video/
Diagnostics/
```

New components would be introduced for:

```text
Navigation/
Routing/
Map/
Rendering/
```

---

# 4. Product Concept

OpenCFMoto iOS would eventually expose two distinct projection modes.

```text
                     OpenCFMoto iOS
                           │
            ┌──────────────┴──────────────┐
            │                             │
            ▼                             ▼
       MIRROR MODE                NAVIGATION MODE

   ScreenCaptureKit                  MapKit
          │                            │
   arbitrary iOS app              MKDirections
          │                            │
          │                       Core Location
          │                            │
          │                     Custom Renderer
          │                            │
          └──────────────┬─────────────┘
                         ▼
                   Video Pipeline
                         │
                    EasyConnect
                         │
                       450NK
```

## Mirror Mode

Advantages:

- supports arbitrary iOS applications;
- fastest path to MVP;
- works with Waze;
- works with Google Maps;
- works with Apple Maps;
- minimal navigation development.

Limitations:

- dependent on screen capture;
- likely dependent on the iPhone remaining logically awake;
- limited control over source application UI.

---

## Navigation Mode

Advantages:

- purpose-built motorcycle UI;
- potentially works while iPhone is locked;
- independent of physical display rendering;
- lower resolution rendering workload;
- lower expected video bandwidth;
- fully controllable layout;
- future CAN/OBD telemetry can be integrated naturally;
- navigation UI can be optimized for glanceability.

Limitations:

- requires navigation functionality;
- requires custom rendering;
- requires route-progress logic;
- requires background execution verification;
- may require additional map data if a full basemap is desired.

---

# 5. Apple MapKit Usage

The application should leverage public Apple APIs rather than attempting to access the private Apple Maps application.

Potential APIs include:

```text
MKMapView
MKLocalSearch
MKLocalSearchCompleter
MKDirections
MKDirections.Request
MKRoute
MKRoute.Step
MKMapItem
Core Location
```

Apple Maps itself is NOT embedded.

The conceptual distinction is:

```text
NOT:

Apple Maps.app
      ↓
OpenCFMoto

BUT:

Apple MapKit APIs
      ↓
OpenCFMoto navigation engine
```

---

# 6. Phone-Side Planning Experience

When the iPhone is unlocked, OpenCFMoto may use `MKMapView` as the primary route-planning UI.

Example:

```text
┌───────────────────────────────┐
│ Where to?                     │
├───────────────────────────────┤
│                               │
│         Apple MapKit          │
│                               │
│                               │
├───────────────────────────────┤
│ Route A              22 min   │
│ Route B              26 min   │
│                               │
│          [ Start ]            │
└───────────────────────────────┘
```

Potential user flow:

```text
Launch OpenCFMoto
      ↓
Search destination
      ↓
MapKit search results
      ↓
Select destination
      ↓
MKDirections calculates routes
      ↓
Select route
      ↓
Start ride
      ↓
TFT navigation begins
```

---

# 7. Do Not Depend on MKMapView for Locked-Screen Rendering

The architecture must not assume that `MKMapView` will continuously produce fresh frames while the device is locked/backgrounded.

Likewise, `MKMapSnapshotter` must not be assumed to provide continuous background map rendering.

Therefore Navigation Mode should separate:

```text
PHONE UI

MKMapView
search
route planning
route selection
```

from:

```text
TFT UI

custom renderer
navigation state
route geometry
maneuver information
```

---

# 8. Navigation Engine

Introduce a platform-independent navigation state layer.

Potential model:

```swift
struct NavigationState {
    var currentLocation: CLLocationCoordinate2D
    var heading: CLLocationDirection
    var speed: CLLocationSpeed

    var route: RouteModel?

    var currentStepIndex: Int
    var nextManeuver: Maneuver?
    var distanceToManeuver: CLLocationDistance

    var remainingDistance: CLLocationDistance
    var expectedArrivalDate: Date?
}
```

Do not make the renderer depend directly on MapKit objects if avoidable.

Instead:

```text
MapKit
   ↓
MapKit Adapter
   ↓
OpenCFMoto Navigation Models
   ↓
Renderer
```

This keeps navigation rendering independently testable.

---

# 9. Route Model

Convert `MKRoute` into internal structures.

Example:

```swift
struct RouteModel {
    let coordinates: [Coordinate]
    let steps: [RouteStep]
    let totalDistance: Double
    let expectedTravelTime: TimeInterval
}
```

```swift
struct RouteStep {
    let instruction: String
    let notice: String?
    let distance: Double
    let coordinates: [Coordinate]
}
```

This creates a stable interface between MapKit and the TFT renderer.

---

# 10. Initial TFT Renderer

Do not begin by attempting to reproduce Apple Maps.

The first renderer should be deliberately simple and navigation-focused.

Example:

```text
┌────────────────────────────────────────┐
│                                        │
│                  ↱                     │
│                                        │
│             TURN RIGHT                 │
│              Main St                   │
│                                        │
│               0.4 MI                   │
│                                        │
├────────────────────────────────────────┤
│ 47 MPH      ETA 2:42      8.2 MI      │
└────────────────────────────────────────┘
```

Required information:

- maneuver;
- maneuver distance;
- road/street name;
- GPS speed;
- ETA;
- remaining route distance.

This requires no basemap.

---

# 11. Second Renderer Stage — Route Geometry

After maneuver-only rendering works, display route geometry.

Example:

```text
┌────────────────────────────────────────┐
│ ↱  0.4 MI                Preston Rd    │
├────────────────────────────────────────┤
│                                        │
│            │                           │
│            │                           │
│            ╰───────────╮               │
│                        │               │
│                        ▲               │
│                                        │
├────────────────────────────────────────┤
│ 48 MPH       ETA 2:42       8.4 MI    │
└────────────────────────────────────────┘
```

Inputs:

```text
MKRoute polyline
current GPS
heading
viewport scale
```

Renderer performs:

```text
geographic coordinates
        ↓
local map projection
        ↓
screen coordinates
        ↓
route line
```

---

# 12. Full Map Rendering

A detailed moving basemap should be considered an independent future phase.

Possible approaches must be researched separately.

Potential options include:

- licensed vector map provider;
- OpenStreetMap-derived vector data;
- offline map packages;
- commercial navigation SDK;
- custom raster/vector tile renderer.

Do NOT scrape or attempt to extract private Apple Maps tiles.

Map-data licensing must be researched before selecting a provider.

---

# 13. Background Navigation Goal

Primary extension goal:

> Maintain active TFT navigation while the iPhone is locked and its physical display is asleep.

Expected lifecycle:

```text
OpenCFMoto foreground
      ↓
Start Navigation
      ↓
start Core Location navigation session
      ↓
start projection
      ↓
lock phone
      ↓
OpenCFMoto background execution
      ↓
location update
      ↓
navigation state update
      ↓
offscreen frame render
      ↓
encode
      ↓
EasyConnect
      ↓
450NK TFT
```

This is a feasibility requirement, not initially an assumed capability.

---

# 14. Critical Feasibility Experiment

Before implementing the full navigation system, create:

```text
EXP-NAV-BG-001
```

## Objective

Determine whether a real iPhone can maintain:

```text
Core Location
+
renderer
+
video pipeline
+
network connection
```

while locked.

---

## Experimental architecture

```text
Physical iPhone
      │
Core Location
      │
Synthetic Navigation State
      │
Simple Offscreen Renderer
      │
frame counter / GPS coordinates
      │
network connection
      │
Mac DashSimulator
```

No 450NK required.

---

## Procedure

1. Install experimental application on physical iPhone.
2. Start navigation/background-location session.
3. Connect to DashSimulator.
4. Begin sending generated frames.
5. Lock the iPhone.
6. Leave screen off.
7. Walk or drive with the device.
8. Run for at least 30 minutes.
9. Inspect received frames and logs.

---

## Record

```text
[ ] Core Location continues updating
[ ] application continues executing
[ ] renderer continues producing frames
[ ] encoder continues operating
[ ] network session remains active
[ ] frames continue reaching receiver
[ ] phone remains locked
[ ] no forced foreground interaction required
[ ] thermal behavior acceptable
[ ] battery consumption recorded
```

---

# 15. Experiment Outcomes

## PASS

If the full pipeline continues while locked:

Proceed with Native Navigation Mode development.

---

## PARTIAL

Example:

```text
location continues
renderer works
network eventually suspended
```

Research background network lifecycle before continuing.

---

## FAIL

If iOS suspends application execution such that continuous TFT navigation is not possible:

Do not invent unsupported workarounds.

Document the limitation.

Evaluate alternatives separately.

---

# 16. Background Location

Navigation Mode may use Core Location capabilities intended for active navigation.

Expected configuration requires research and validation around:

```text
location background mode
allowsBackgroundLocationUpdates
CLBackgroundActivitySession
automotiveNavigation activity type
```

Use only public APIs.

Background behavior must be verified on real hardware.

---

# 17. Renderer Architecture

Proposed abstraction:

```swift
protocol TFTNavigationRenderer {
    func render(
        navigationState: NavigationState,
        configuration: RenderConfiguration
    ) throws -> RenderedFrame
}
```

Potential implementations:

```text
ManeuverRenderer
RouteRenderer
FutureMapRenderer
```

Output should match the native CFMoto projection dimensions whenever practical.

Example:

```text
RenderedFrame
└── CVPixelBuffer
```

This can feed directly into the existing MVP video pipeline.

---

# 18. Reuse Existing MVP Video Pipeline

Navigation Mode should not implement a second EasyConnect/video stack.

Reuse:

```text
RenderedFrame
     ↓
VideoPipeline
     ↓
FramePacketizer
     ↓
EasyConnectClient
     ↓
BikeTransport
```

Only the frame source changes.

MVP:

```text
ScreenCaptureFrameSource
```

Navigation:

```text
NavigationRenderFrameSource
```

Potential common interface:

```swift
protocol ProjectionFrameSource {
    func start() async throws
    func frames() -> AsyncStream<ProjectionFrame>
    func stop() async
}
```

---

# 19. Rendering Rate

Navigation does not require gaming-class frame rates.

Initial target:

```text
10–15 FPS
```

Potential update rates:

```text
GPS:
1–10 Hz

navigation state:
1–10 Hz

ETA:
~1 Hz

renderer:
10–15 FPS

video:
10–15 FPS
```

Interpolate rider movement between GPS updates if necessary.

---

# 20. Performance Goals

Native Navigation Mode should aim to improve:

```text
battery consumption
thermal behavior
Wi-Fi bandwidth
encoder load
GPU load
```

compared with full iPhone screen mirroring.

Record during experiments:

```text
CPU utilization
GPU utilization
thermal state
memory
encoded bitrate
battery loss/hour
frames/sec
dropped frames
```

---

# 21. Future Motorcycle HUD Integration

Navigation Mode should intentionally leave space for future telemetry.

Initial:

```text
┌────────────────────────────────────────┐
│                                        │
│             NAVIGATION                 │
│                                        │
├────────────────────────────────────────┤
│ 47 MPH       ETA 2:42       8.4 MI    │
└────────────────────────────────────────┘
```

Future:

```text
┌────────────────────────────────────────┐
│                                        │
│             NAVIGATION                 │
│                                        │
├────────────────────────────────────────┤
│ 47 MPH │ G4 │ 5.2k RPM │ 186° │ 72% │
└────────────────────────────────────────┘
```

The renderer should consume a broader future model:

```swift
struct RideState {
    var navigation: NavigationState
    var motorcycle: MotorcycleState?
}
```

Motorcycle telemetry remains outside this extension until a separate CAN/OBD project is approved.

---

# 22. Suggested Repository Additions

After MVP completion:

```text
OpenCFMoto/
├── Navigation/
│   ├── NavigationSession.swift
│   ├── NavigationState.swift
│   ├── RouteModel.swift
│   ├── RouteStep.swift
│   ├── Maneuver.swift
│   ├── MapKitRouteProvider.swift
│   └── RouteProgressTracker.swift
│
├── Rendering/
│   ├── TFTNavigationRenderer.swift
│   ├── ManeuverRenderer.swift
│   ├── RouteRenderer.swift
│   └── ProjectionTransform.swift
│
└── Location/
    ├── LocationProvider.swift
    └── CoreLocationProvider.swift
```

Tests:

```text
OpenCFMotoTests/
├── Navigation/
└── Rendering/
```

---

# 23. Navigation Testing

Navigation logic should be testable without moving a physical phone.

Provide:

```text
LocationProvider
├── CoreLocationProvider
└── SimulatedLocationProvider
```

Simulated location should replay predefined traces.

Example:

```text
Tests/Fixtures/routes/
├── straight-road.json
├── right-turn.json
├── freeway-exit.json
├── reroute.json
└── missed-turn.json
```

---

# 24. Route Replay Tests

Example:

```text
Recorded GPS Trace
      ↓
SimulatedLocationProvider
      ↓
NavigationEngine
      ↓
Renderer
      ↓
Golden Frames
```

Test:

- maneuver transitions;
- distance countdown;
- route progress;
- ETA updates;
- heading changes;
- route completion;
- wrong-way movement;
- missed turns.

---

# 25. Golden Rendering Tests

For deterministic navigation states, generate known output.

Examples:

```text
test_right_turn_400m
test_left_turn_50m
test_freeway_exit
test_route_complete
```

Compare rendered output to golden images using perceptual or pixel-level thresholds where stable.

---

# 26. GPS Replay Simulator

Extend development tools with:

```text
Tools/
└── RouteReplay/
```

Capabilities:

```text
load GPS trace
set playback speed
pause
resume
jump
simulate GPS loss
simulate heading noise
simulate speed changes
```

This enables navigation testing at a desk.

---

# 27. Fault Conditions

Navigation Mode must handle:

```text
GPS lost
poor accuracy
route request failure
network unavailable
destination unreachable
route exhausted
user deviates from route
projection connection lost
motorcycle turned off
app restored after interruption
```

No unexpected condition should crash the application.

---

# 28. Rerouting

Do not include rerouting in the earliest feasibility experiment.

Suggested phases:

```text
NAV-1
static route following

NAV-2
route progress

NAV-3
off-route detection

NAV-4
rerouting
```

Rerouting should use supported routing APIs and have its own requirements/tests.

---

# 29. Product Documentation Changes

Once Navigation Mode passes verification, update:

```text
docs/product/
├── FEATURES.md
├── USER_GUIDE.md
├── SETUP_GUIDE.md
├── TESTING_GUIDE.md
├── LIMITATIONS.md
└── ROADMAP.md
```

Do not document Native Navigation Mode as supported before hardware/background verification.

Before release:

```text
ROADMAP:
Native Navigation Mode — Planned/Experimental
```

After verified release:

```text
FEATURES:
Native Navigation Mode — Supported
```

---

# 30. Navigation Mode User Flow

Potential product experience:

```text
OpenCFMoto

[ Mirror Phone ]

[ Navigation ]
```

Select Navigation:

```text
Search destination
      ↓
choose location
      ↓
select route
      ↓
Start Ride
```

Then:

```text
450NK projection begins
      ↓
user locks iPhone
      ↓
phone placed in pocket
      ↓
TFT remains navigation display
```

---

# 31. Future User Experience

Potential TFT layout:

```text
┌─────────────────────────────────────────┐
│ ↱  0.4 MI                    Preston Rd │
├─────────────────────────────────────────┤
│                                         │
│               ╭────────                 │
│               │                         │
│           ────╯                         │
│              ▲                          │
│                                         │
├─────────────────────────────────────────┤
│ 48 MPH       ETA 2:42       8.4 MI     │
└─────────────────────────────────────────┘
```

The design priorities should be:

1. readability;
2. glanceability;
3. low visual clutter;
4. large maneuver information;
5. predictable placement;
6. minimal interaction while riding.

---

# 32. Safety-Oriented UX

The motorcycle TFT UI should intentionally provide less interaction than the phone setup UI.

Destination entry should occur:

- before riding;
- while stopped;
- using the iPhone.

TFT UI should focus on:

```text
current route
next maneuver
distance
ETA
speed
status
```

Avoid small touch controls and dense menus while riding.

---

# 33. Phase Plan

## NAV-0 — Feasibility

Prove locked-device background rendering and transmission.

Required:

```text
Core Location
      ↓
Synthetic renderer
      ↓
DashSimulator
```

No MapKit route required.

---

## NAV-1 — MapKit Routing

Implement:

```text
destination search
route calculation
route selection
internal route model
```

---

## NAV-2 — Maneuver Navigation

Render:

```text
next maneuver
road name
distance
ETA
remaining distance
GPS speed
```

No map required.

---

## NAV-3 — Route Geometry

Add:

```text
route polyline
vehicle position
heading
viewport tracking
```

---

## NAV-4 — Background Hardware Validation

Verify:

```text
locked iPhone
      ↓
navigation
      ↓
450NK TFT
```

for sustained sessions.

---

## NAV-5 — Rerouting

Implement:

```text
off-route detection
new route request
route replacement
```

---

## NAV-6 — Rich Map

Research and potentially integrate detailed basemap data.

This is optional.

---

# 34. Git Development Strategy

This extension follows the main project's Git rules.

Suggested branches:

```text
research/background-navigation
research/map-data-options

feat/navigation-models
feat/mapkit-routing
feat/navigation-session
feat/maneuver-renderer
feat/route-renderer

test/gps-route-replay
test/navigation-background
```

---

# 35. Navigation Milestone Tags

Potential tags:

```text
nav-gate-0
background feasibility proven

nav-gate-1
MapKit routing integrated

nav-gate-2
maneuver navigation complete

nav-gate-3
route renderer complete

nav-gate-4
locked-phone 450NK validation complete

v0.2.0-alpha
Native Navigation Mode alpha
```

---

# 36. Agent Workflow

When work begins, use specialized agents.

## Navigation Platform Research Agent

Research:

```text
MapKit
MKDirections
Core Location
background navigation
background networking
map-data restrictions
```

---

## Navigation Engine Agent

Own:

```text
Navigation/
Location/
```

---

## Renderer Agent

Own:

```text
Rendering/
```

---

## Navigation Test Agent

Own:

```text
route replay
golden rendering
location simulation
background lifecycle tests
```

---

## Background Verification Agent

Specifically attempt to disprove the assumption that Navigation Mode continues reliably while locked.

This agent must test on physical hardware.

---

# 37. Independent Review Requirements

Before Native Navigation Mode becomes supported, require:

```text
iOS API review
navigation logic review
renderer review
background execution review
battery/thermal review
hardware verification
product documentation verification
```

---

# 38. Definition of Done

Native Navigation Mode is complete only when:

```text
[ ] MapKit destination search works.

[ ] Route calculation works.

[ ] Route can be converted into internal navigation model.

[ ] Core Location updates route progress.

[ ] Maneuver information updates correctly.

[ ] Custom renderer works independently of MKMapView.

[ ] Projection uses existing EasyConnect stack.

[ ] Navigation continues while phone is locked.

[ ] Projection continues while phone is locked.

[ ] 30+ minute locked-device session verified.

[ ] Route replay tests pass.

[ ] Navigation unit tests pass.

[ ] Background behavior tests pass.

[ ] Hardware test passes on 450NK.

[ ] Battery/thermal behavior documented.

[ ] Engineering docs updated.

[ ] Product docs updated.

[ ] Independent verification reports no blockers.

[ ] Exact verified Git revision is tagged.
```

---

# 39. Stop Conditions

Stop implementation and document findings if:

## Background execution fails

If iOS reliably suspends the required rendering/network workload when locked, do not claim locked-device support.

---

## MapKit limitation blocks required route data

Investigate supported alternatives rather than private APIs.

---

## Detailed map rendering requires unlicensed data

Stop and resolve mapping/data licensing before proceeding.

---

## Projection architecture must be fundamentally rewritten

Reevaluate whether Native Navigation Mode should share the MVP EasyConnect/video stack before duplicating infrastructure.

---

# 40. Long-Term Vision

The completed application may ultimately provide:

```text
                    OpenCFMoto iOS

                    ┌────────────┐
                    │  Ride Home │
                    └─────┬──────┘
                          │
             ┌────────────┴────────────┐
             │                         │
             ▼                         ▼

        MIRROR MODE              NAVIGATION MODE

      arbitrary apps            native navigation
           │                           │
           │                     optimized renderer
           │                           │
           └────────────┬──────────────┘
                        │
                 EasyConnect Core
                        │
                   CFMoto TFT
```

Later:

```text
Navigation Mode
      +
GPS
      +
CAN / OBD
      ↓
Integrated motorcycle dashboard
```

Example:

```text
┌────────────────────────────────────────┐
│ ↱ 0.4 MI                    Preston Rd │
├────────────────────────────────────────┤
│                                        │
│                route                   │
│                  ▲                     │
│                                        │
├────────────────────────────────────────┤
│ 48 MPH │ G4 │ 5.2k │ 186°F │ 72%    │
└────────────────────────────────────────┘
```

This extension should therefore be designed as the bridge between the initial screen-mirroring proof of concept and a complete motorcycle-native navigation/dashboard experience.

---

# 41. Activation Rule

Codex MUST NOT begin implementing this extension solely because this document exists.

Work on this document becomes active only after the initial Mirroring MVP has met its Definition of Done and has a verified release/tag.

Until then:

```text
Status: POST-MVP / PLANNED
```

The Mirroring MVP remains the development priority.