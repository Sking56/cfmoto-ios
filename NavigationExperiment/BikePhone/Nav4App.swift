import SwiftUI
import NavPlanning
#if NAV6
import NavProjection
#endif
import PlannerState

extension OriginLocator: OriginLocating {}

private struct SelectedTrip: Identifiable {
    let id = UUID()
    let route: RouteModel
    let destination: Destination
}

#if !NAV12
@main
struct Nav4App: App {
    @State private var planner = PlannerModel(locator: OriginLocator())
    @State private var selected: SelectedTrip?

    var body: some Scene {
        WindowGroup {
            PlannerScreen(model: planner, projectRoute: { route in
                guard let target = planner.destination else { return }
                selected = SelectedTrip(route: route, destination: target)
            })
            .sheet(item: $selected) { trip in
                BikeSheet(route: trip.route, destination: trip.destination)
            }
            .preferredColorScheme(.dark)
            #if DEBUG && targetEnvironment(simulator)
            .task {
                guard CommandLine.arguments.contains("-previewBikeSheet"),
                      let start = try? RouteCoordinate(latitude: 0, longitude: 0),
                      let end = try? RouteCoordinate(latitude: 0, longitude: 0.01),
                      let route = try? RouteModel(name: "Sample route", coordinates: [start, end],
                                                  steps: [], totalDistance: 1112, expectedTravelTime: 120)
                else { return }
                guard let destination = try? Destination(name: "Sample", subtitle: nil, coordinate: end) else { return }
                selected = SelectedTrip(route: route, destination: destination)
            }
            #endif
        }
    }
}

private struct BikeSheet: View {
    let route: RouteModel
    let destination: Destination
    @State private var pairing = BikePairing()
    @State private var ride = BikeRideModel()
    @State private var minutes = 1
    @State private var daylight = false
    @State private var retry = false
    @State private var reroute = false
    @State private var consent = false
    #if NAV6
    @State private var roadMap: DashboardRoadMap?
    @State private var streets = StreetCoverage()
    #endif
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(route.name, systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.headline)
                    if !ride.busy {
                        #if NAV8
                        #if NAV9
                        Text("Choose how to load the map, then join the dashboard Wi-Fi while parked.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        #else
                        Text("Prepare your map while online, then join the dashboard Wi-Fi while parked.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        #endif
                        #else
                        Text("Switch to the dashboard Wi-Fi while parked. Keep this screen open until video starts.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        #endif
                    }
                }
                if !ride.busy {
                    #if NAV8
                    if roadMap == nil {
                        StreetControls(route: route, ride: ride, streets: streets)
                            .disabled(pairing.busy)
                    }
                    #endif
                    Section {
                        BikePairingView(pairing: pairing)
                    } footer: {
                        Text("The QR stays in memory. iOS may save the Wi-Fi network.")
                    }
                    #if NAV6
                    #if !NAV8
                    if roadMap == nil {
                        StreetControls(route: route, ride: ride, streets: streets)
                            .disabled(pairing.busy)
                    }
                    #endif
                    if !streets.enabled {
                        Section {
                            DisclosureGroup("Import your own streets") { RoadImportView(map: $roadMap) }
                        }.disabled(pairing.busy)
                    }
                    #endif
                    Section("Stationary test") {
                        Picker("Duration", selection: $minutes) {
                            ForEach([1, 5, 30], id: \.self) { Text("\($0) min").tag($0) }
                        }
                        Toggle("Daylight colors", isOn: $daylight)
                        Toggle("Retry once while app is open", isOn: $retry)
                        #if NAV5
                        Toggle("Automatic rerouting", isOn: $reroute)
                        if reroute {
                            Text("When you leave the route, MapKit uses your current location and destination to request new directions. Internet access is required.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        #endif
                        Toggle("Share my route, position and speed with this dashboard", isOn: $consent)
                            .disabled(!pairing.paired)
                    }
                    .disabled(pairing.busy)
                }
                Section("Session") {
                    Label(ride.status, systemImage: ride.stats.streaming ? "location.fill" : "circle")
                    #if NAV6
                    if ride.busy && streets.enabled {
                        Text(streets.message).font(.footnote)
                        #if NAV8
                        if streets.outsideCoverage {
                            Label("No saved map nearby. Route guidance continues.", systemImage: "map")
                                .font(.footnote)
                        }
                        if streets.busy { Button("Stop preparing map") { streets.stopPreparing() } }
                        #else
                        if streets.busy { Button("Stop preparing streets") { streets.cancel() } }
                        #endif
                    }
                    #endif
                    if ride.busy {
                        let seconds = max(0, minutes * 60 - Int(ride.diagnostics.elapsed))
                        LabeledContent("Time left", value: String(format: "%d:%02d", seconds / 60, seconds % 60))
                            .monospacedDigit()
                    }
                    if let image = ride.stats.preview {
                        Image(decorative: image, scale: 1).resizable().aspectRatio(2, contentMode: .fit)
                            .accessibilityLabel("Dashboard preview")
                    }
                }
                if ride.busy || ride.stats.rendered > 0 || ride.diagnostics.elapsed > 0 {
                    BikeDiagnosticsView(diagnostics: ride.diagnostics)
                    #if NAV8
                    if ride.diagnostics.automaticMap {
                        Section {
                            #if NAV9
                            if ride.diagnostics.liveMap {
                                LabeledContent("Live areas saved", value: String(streets.liveDownloaded))
                                LabeledContent("Cellular tile transfers", value: String(streets.cellularTiles))
                                #if NAV10
                                LabeledContent("Map retries", value: String(streets.mapRetries))
                                LabeledContent("Map recoveries", value: String(streets.mapRecoveries))
                                #endif
                                if streets.liveLimited {
                                    Text("Live map limit reached. Using saved areas.")
                                } else if streets.liveUnavailable {
                                    Text("Live map unavailable. Guidance continues with saved areas.")
                                }
                            }
                            #endif
                            LabeledContent("Saved area checks", value: String(streets.windowLoads))
                            LabeledContent("No saved area", value: String(streets.windowMisses))
                            LabeledContent("With map detail", value: String(ride.diagnostics.detailed))
                            LabeledContent("Route only", value: String(ride.diagnostics.routeOnly))
                            LabeledContent("Detail restored", value: String(ride.diagnostics.restorations))
                        } header: {
                            Text("Map coverage")
                        } footer: {
                            Text("Counts new navigation drawings. Repeated video frames and full-screen status messages are excluded.")
                        }
                    }
                    #endif
                    #if NAV5
                    if ride.reroutingEnabled {
                        Section("Rerouting") {
                            LabeledContent("Requests", value: String(ride.requests))
                            LabeledContent("Routes applied", value: String(ride.replacements))
                        }
                    }
                    #endif
                }
            }
            .navigationTitle("Bike projection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.disabled(ride.busy)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Group {
                    if ride.busy {
                        Button("Stop projection", role: .destructive) { ride.stop() }
                    } else if pairing.busy {
                        Button("Stop pairing") { pairing.stop() }
                    } else {
                        Button("Verify and start projection") {
                            pairing.verify { service in
                                guard consent, phase == .active else { return }
                                #if NAV6
                                ride.streetCoverage = streets
                                ride.roadMap = roadMap ?? streets.map
                                #endif
                                ride.start(route: route, service: service, minutes: minutes, daylight: daylight,
                                           retryOnce: retry, pairing: pairing,
                                           rerouteTo: reroute ? destination : nil)
                                consent = false
                            }
                        }
                        .disabled(!pairing.paired || !consent || phase != .active)
                    }
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .frame(maxWidth: .infinity).padding().background(.bar)
            }
        }
        #if DEBUG && targetEnvironment(simulator) && NAV5
        .task {
            if CommandLine.arguments.contains("-previewScannedQR") && !pairing.paired {
                pairing.importPairing("https://pairing.example.invalid/?ssid=SYNTHETIC-AP&pwd=fixture-only-0001&auth=wpa2-psk&action=9")
            }
        }
        #endif
        .tint(PlannerStyle.mint)
        .interactiveDismissDisabled(ride.busy)
        .onChange(of: pairing.revision) { _, _ in consent = false }
        .onChange(of: phase) { _, next in
            if next == .background && !ride.busy {
                if pairing.busy { pairing.stop() }
                consent = false
            }
        }
        .onDisappear {
            pairing.stop()
            ride.stop()
            #if NAV6
            streets.cancel()
            #endif
        }
    }
}

#endif
