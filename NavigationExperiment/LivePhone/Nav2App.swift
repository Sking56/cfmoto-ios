import SwiftUI
import NavPlanning
import PlannerState

extension OriginLocator: OriginLocating {}

private struct SelectedTrip: Identifiable {
    let id = UUID()
    let route: RouteModel
}

@main
struct Nav2App: App {
    @State private var planner = PlannerModel(locator: OriginLocator())
    @State private var selected: SelectedTrip?

    var body: some Scene {
        WindowGroup {
            PlannerScreen(model: planner, projectRoute: { route in
                selected = SelectedTrip(route: route)
            })
            .sheet(item: $selected) { trip in
                RideSheet(route: trip.route)
            }
            .preferredColorScheme(.dark)
            #if DEBUG && targetEnvironment(simulator)
            .task {
                guard CommandLine.arguments.contains("-previewWalkingSheet"),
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

private struct RideSheet: View {
    let route: RouteModel
    @State private var model = LiveRideModel()

    var body: some View {
        LiveRideView(route: route, model: model)
            .interactiveDismissDisabled(model.busy)
            .onDisappear { model.stop() }
    }
}
