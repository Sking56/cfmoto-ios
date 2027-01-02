#if NAV12
import SwiftUI
import NavPlanning
import NavProjection
import PlannerState

@main
struct Nav12App: App {
    #if NAV13
    private enum Mode { case home, navigation, mirror }
    @Environment(\.scenePhase) private var scenePhase
    @State private var mode: Mode = .home
    #if ALPHA2
    // Keep the working stop queue across trips back to the mode picker.
    @State private var navigationRide = BikeRideModel()
    #endif
    @StateObject private var wifi = WiFiConnectionModel(joining: AppleWiFiJoining(), checking: AppleWiFiEndpointCheck())
    #endif

    var body: some Scene {
        WindowGroup {
            #if NAV13
            Group {
                switch mode {
                case .home:
                    RideHome(navigate: { mode = .navigation }, mirror: { mode = .mirror })
                case .navigation:
                    #if ALPHA2
                    NavigationMode(close: { mode = .home }, sharedWiFi: wifi, ride: navigationRide)
                    #else
                    NavigationMode(close: { mode = .home }, sharedWiFi: wifi)
                    #endif
                case .mirror:
                    MirrorMode(close: { mode = .home }, wifi: wifi)
                }
            }
            .preferredColorScheme(.dark)
            .onChange(of: scenePhase, initial: true) { _, phase in
                wifi.setForeground(phase != .background)
            }
            #if DEBUG && targetEnvironment(simulator)
            .task {
                let arguments = CommandLine.arguments
                if arguments.contains("-previewNavigation") { mode = .navigation }
                if arguments.contains("-previewMirror") { mode = .mirror }
            }
            #endif
            #else
            NavigationMode()
            #endif
        }
    }
}

private struct NavigationMode: View {
    var close: (() -> Void)?
    var sharedWiFi: WiFiConnectionModel? = nil
    @State private var planner = PlannerModel(locator: OriginLocator())
    #if ALPHA2
    let ride: BikeRideModel
    #else
    @State private var ride = BikeRideModel()
    #endif
    @State private var streets = StreetCoverage()
    @State private var pairing = BikePairing()
    @State private var setup = false
    @State private var requestedRoute: RouteModel?
    @State private var preferences = RiderPreferences.load()

    var body: some View {
        Group {
            PlannerScreen(model: planner, projectRoute: select, openDashboard: {
                requestedRoute = nil
                setup = true
            }, dashboardStatus: ride.status, projecting: ride.busy, guiding: ride.guiding, stopProjection: { ride.stop() },
            endGuidance: endGuidance, returnHome: close.map { action in
                {
                    guard !ride.busy, !pairing.busy, !streets.busy, !setup else { return }
                    planner.cancel()
                    streets.cancel()
                    action()
                }
            }, canReturnHome: !ride.busy && !pairing.busy && !streets.busy && !setup)
            .onAppear {
                if let sharedWiFi, !pairing.paired, !ride.busy { pairing.useSharedPairing(sharedWiFi) }
            }
            #if NAV15
            .environment(ride)
            .onChange(of: ride.trip.active) { _, active in
                if active { planner.cancel() }
            }
            #endif
            .environment(\.metricPlannerDistances, preferences.metric)
            .sheet(isPresented: $setup) {
                DashboardSetup(ride: ride, streets: streets, pairing: pairing, planner: planner,
                               route: requestedRoute, preferences: $preferences, endGuidance: endGuidance)
            }
            .onChange(of: ride.guiding) { wasGuiding, guiding in
                if wasGuiding && !guiding { requestedRoute = nil }
            }
            .onChange(of: preferences) { _, value in value.save() }
            .preferredColorScheme(.dark)
            #if DEBUG && targetEnvironment(simulator)
            .task {
                setup = CommandLine.arguments.contains("-previewBikeSheet")
                #if NAV15
                if CommandLine.arguments.contains("-previewTrip"), ride.trip.stops.isEmpty {
                    for (i, name) in ["Coastal lookout", "Marina overlook"].enumerated() {
                        if let point = try? RouteCoordinate(latitude: 37.77 + Double(i) * 0.03, longitude: -122.46),
                           let place = try? Destination(name: name, subtitle: "Sample stop", coordinate: point) {
                            ride.trip.append(place)
                        }
                    }
                }
                #endif
            }
            #endif
        }
    }

    private func select(_ route: RouteModel) {
        guard !planner.isDemo, let destination = planner.destination else { return }
        if ride.busy {
            ride.setGuidance(route, destination: destination, avoidances: planner.avoidances)
            #if NAV15
            if ride.changingGuidance { planner.cancel() }
            #endif
        } else {
            requestedRoute = route
        }
        setup = true
    }

    private func endGuidance() {
        ride.setGuidance(nil, destination: nil, avoidances: planner.avoidances)
    }
}

private struct DashboardSetup: View {
    let ride: BikeRideModel
    let streets: StreetCoverage
    let pairing: BikePairing
    let planner: PlannerModel
    let route: RouteModel?
    @Binding var preferences: RiderPreferences
    let endGuidance: () -> Void
    @State private var consent = false
    @State private var minutes = 0
    @State private var locator = OriginLocator()
    @State private var locating = false
    @State private var locationID = UUID()
    @State private var issue: String?
    @State private var imported: DashboardRoadMap?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack {
            List {
                if ride.busy {
                    active
                } else {
                    #if NAV16
                    RideReadinessView(ride: ride, pairing: pairing, route: route, destination: planner.destination)
                    #endif
                    Section {
                        #if !NAV16
                        Label(route?.name ?? "Map without a destination", systemImage: route == nil ? "map" : "arrow.triangle.turn.up.right.diamond")
                            .font(.headline)
                        #endif
                        Text(route == nil ? "Start the map now. Choose a destination from the planner whenever you’re parked." : "After arrival, the map stays on until you stop projection.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        #if NAV15
                        if route != nil && ride.trip.stops.count > 1 {
                            Text("Trip with \(ride.trip.stops.count) stops. Apple Maps receives your location and the next destination as each leg starts.")
                        }
                        #endif
                        if ride.status != "Ready" { Text(ride.status).foregroundStyle(PlannerStyle.mint) }
                        if let issue { Text(issue).foregroundStyle(.orange) }
                    }
                    Section {
                        BikePairingView(pairing: pairing).disabled(locating)
                    } footer: { Text("The QR stays in memory. iOS may save the Wi-Fi network.") }
                    if imported == nil {
                        StreetControls(route: route, ride: ride, streets: streets)
                            .disabled(pairing.busy || locating)
                    }
                    options.disabled(pairing.busy || locating)
                    Section {
                        Toggle("Share position, speed and any selected route with this dashboard", isOn: $consent)
                            .disabled(!pairing.paired || pairing.busy || locating)
                    } footer: {
                        Text("Projection continues while locked. Stop it from the ride planner.")
                    }
                }
                if ride.busy || ride.diagnostics.elapsed > 0 {
                    Section {
                        NavigationLink("Projection diagnostics") {
                            List {
                                BikeDiagnosticsView(diagnostics: ride.diagnostics)
                                #if NAV13
                                Section("Share") { RideReportView(diagnostics: ride.diagnostics) }
                                #endif
                                Section("Map coverage") {
                                    LabeledContent("Live areas saved", value: String(streets.liveDownloaded))
                                    LabeledContent("Cellular tile transfers", value: String(streets.cellularTiles))
                                    LabeledContent("Map retries", value: String(streets.mapRetries))
                                    LabeledContent("Map recoveries", value: String(streets.mapRecoveries))
                                    LabeledContent("Saved area checks", value: String(streets.windowLoads))
                                    LabeledContent("No saved area", value: String(streets.windowMisses))
                                    LabeledContent("With map detail", value: String(ride.diagnostics.detailed))
                                    LabeledContent("Without detail", value: String(ride.diagnostics.routeOnly))
                                    LabeledContent("Detail restored", value: String(ride.diagnostics.restorations))
                                }
                                Section("Rerouting") {
                                    LabeledContent("Requests", value: String(ride.requests))
                                    LabeledContent("Routes applied", value: String(ride.replacements))
                                }
                            }.navigationTitle("Diagnostics")
                        }
                    }
                }
            }
            .navigationTitle("Bike dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ride.busy ? "Planner" : "Done") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Group {
                    if ride.busy {
                        Button("Stop projection", role: .destructive) { ride.stop() }
                    } else if pairing.busy || locating {
                        Button("Cancel connection") { cancelConnection() }
                    } else {
                        Button(route == nil ? "Start map" : "Start guidance", action: start)
                            .disabled(!consent || !pairing.paired || phase != .active || streets.busy ||
                                      (imported == nil && (!streets.enabled || (!streets.liveEnabled && streets.storageCount == 0 && streets.map == nil))))
                    }
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .frame(maxWidth: .infinity).padding().background(.bar)
            }
        }
        .tint(PlannerStyle.mint)
        .onAppear { if !ride.busy { streets.mapBudget = preferences.mapBudget } }
        .onChange(of: streets.mapBudget) { _, value in preferences.mapBudget = value }
        .onChange(of: pairing.revision) { _, _ in consent = false }
        .onChange(of: phase) { _, next in
            if next == .background && !ride.busy { cancelConnection() }
        }
        .onDisappear {
            if !ride.busy { cancelConnection(); streets.cancel() }
        }
    }

    private var active: some View {
        Section {
            Label(ride.changingGuidance ? "Updating guidance…" : ride.status, systemImage: ride.guiding ? "arrow.triangle.turn.up.right.diamond" : "map")
                .font(.headline)
            if let image = ride.stats.preview {
                Image(decorative: image, scale: 1).resizable().aspectRatio(2, contentMode: .fit)
            }
            if streets.enabled { Text(streets.message).font(.subheadline).foregroundStyle(.secondary) }
            if ride.minutes > 0 {
                LabeledContent("Seconds left", value: String(max(0, ride.minutes * 60 - Int(ride.diagnostics.elapsed))))
            }
            #if NAV15
            if ride.trip.active, let stop = ride.trip.stops.first {
                LabeledContent("Next stop", value: stop.name)
                LabeledContent("Stops remaining", value: String(ride.trip.stops.count))
                NextLegStatus(ride: ride)
                if !ride.guiding {
                    Button("End trip and keep map", action: endGuidance).disabled(ride.tripLocked)
                }
            }
            #endif
            Button(ride.guiding ? "Choose another destination" : "Choose destination") { dismiss() }
            if ride.guiding {
                Button("End guidance and keep map", action: endGuidance).disabled(ride.changingGuidance)
            }
        } footer: { Text("Returning to the planner keeps projection running.") }
    }

    private var options: some View {
        Section {
            DisclosureGroup("Rider preferences") {
                Picker("Units", selection: $preferences.metric) {
                    Text("Miles").tag(false)
                    Text("Kilometers").tag(true)
                }
                Picker("Colors", selection: $preferences.theme) {
                    Text("Automatic").tag(RiderTheme.automatic)
                    Text("Day").tag(RiderTheme.day)
                    Text("Night").tag(RiderTheme.night)
                }
                Toggle("Automatic rerouting", isOn: $preferences.automaticRerouting)
                Text("Rerouting sends your location and destination to Apple Maps.").font(.footnote)
                Toggle("Retry once while app is open", isOn: $preferences.retryOnce)
            }
            DisclosureGroup("Advanced") {
                Picker("Projection timer", selection: $minutes) {
                    Text("Until stopped").tag(0)
                    ForEach([1,5,30], id: \.self) { Text("\($0) min").tag($0) }
                }
                if !streets.enabled { RoadImportView(map: $imported) }
            }
        }
    }

    private func cancelConnection() {
        consent = false
        locating = false
        locationID = UUID()
        locator.cancel()
        if pairing.busy { pairing.stop() }
    }

    private func start() {
        issue = nil
        let token = UUID()
        locationID = token
        locating = true
        Task {
            guard token == locationID else { return }
            do { _ = try await locator.locate() }
            catch {
                if token == locationID && locating { issue = error.localizedDescription; locating = false }
                return
            }
            guard token == locationID else { return }
            locating = false
            guard consent, phase == .active else { return }
            pairing.verify { service in
                guard consent, phase == .active else { return }
                ride.streetCoverage = streets
                ride.roadMap = imported ?? streets.map
                ride.start(route: route, service: service, minutes: minutes, daylight: false,
                           retryOnce: preferences.retryOnce, pairing: pairing,
                           rerouteTo: preferences.automaticRerouting && route != nil ? planner.destination : nil,
                           preferences: preferences, provider: planner.rerouteProvider())
                #if NAV15
                if ride.busy, route != nil, let first = planner.destination {
                    ride.startTrip(at: first, avoidances: planner.avoidances)
                }
                #endif
                consent = false
            }
        }
    }
}
#endif
