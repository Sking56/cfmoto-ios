import SwiftUI
import NavPlanning
import PlannerState

extension OriginLocator: OriginLocating {}

private struct SelectedTrip: Identifiable {
    let id = UUID()
    let route: RouteModel
}

@main
struct Nav4App: App {
    @State private var planner = PlannerModel(locator: OriginLocator())
    @State private var selected: SelectedTrip?

    var body: some Scene {
        WindowGroup {
            PlannerScreen(model: planner, projectRoute: { route in
                selected = SelectedTrip(route: route)
            })
            .sheet(item: $selected) { trip in
                BikeSheet(route: trip.route)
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
                selected = SelectedTrip(route: route)
            }
            #endif
        }
    }
}

private struct BikeSheet: View {
    let route: RouteModel
    @State private var pairing = BikePairing()
    @State private var ride = BikeRideModel()
    @State private var minutes = 1
    @State private var daylight = false
    @State private var retry = false
    @State private var consent = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(route.name, systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.headline)
                    if !ride.busy {
                        Text("Switch to the dashboard Wi-Fi while parked. Keep this screen open until video starts.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if !ride.busy {
                    Section {
                        BikePairingView(pairing: pairing)
                    } footer: {
                        Text("The QR stays in memory. iOS may save the Wi-Fi network.")
                    }
                    Section("Stationary test") {
                        Picker("Duration", selection: $minutes) {
                            ForEach([1, 5, 30], id: \.self) { Text("\($0) min").tag($0) }
                        }
                        Toggle("Daylight colors", isOn: $daylight)
                        Toggle("Retry once while app is open", isOn: $retry)
                        Toggle("Share my route, position and speed with this dashboard", isOn: $consent)
                            .disabled(!pairing.paired)
                    }
                    .disabled(pairing.busy)
                }
                Section("Session") {
                    Label(ride.status, systemImage: ride.stats.streaming ? "location.fill" : "circle")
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
                                ride.start(route: route, service: service, minutes: minutes, daylight: daylight,
                                           retryOnce: retry, pairing: pairing)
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
        .tint(PlannerStyle.mint)
        .interactiveDismissDisabled(ride.busy)
        .onChange(of: pairing.revision) { _, _ in consent = false }
        .onChange(of: phase) { _, next in
            if next == .background && !ride.busy {
                if pairing.busy { pairing.stop() }
                consent = false
            }
        }
        .onDisappear { pairing.stop(); ride.stop() }
    }
}
