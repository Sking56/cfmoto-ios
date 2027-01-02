#if NAV16
import CoreLocation
import NavPlanning
import SwiftUI

/// A passive summary for dashboard setup. Pairing and permission actions stay
/// in the existing setup controls.
@MainActor
struct RideReadinessView: View {
    let ride: BikeRideModel
    let pairing: BikePairing
    let route: RouteModel?
    let destination: Destination?

    @Environment(\.scenePhase) private var phase
    @State private var authorization: CLAuthorizationStatus = .notDetermined

    private var stops: [Destination] {
        guard route != nil, let destination else { return [] }
        if ride.trip.stops.first == destination { return ride.trip.stops }
        return [destination]
    }

    private var locationStatus: String {
        switch authorization {
        case .authorizedAlways, .authorizedWhenInUse:
            return "Allowed"
        case .notDetermined:
            return "Requested at start"
        case .denied, .restricted:
            return "Unavailable · check Settings"
        @unknown default:
            return "Unknown"
        }
    }

    var body: some View {
        Section {
            #if !ALPHA2
            LabeledContent("Dashboard", value: pairing.busy ? "Connecting" :
                            (pairing.paired ? "QR paired" : "Pairing required"))
            #endif
            LabeledContent("Mode", value: route == nil ? "Map only" : "Route guidance")
            if let first = stops.first {
                LabeledContent("First stop", value: first.name)
                LabeledContent("Stops", value: String(stops.count))
            } else if route != nil {
                LabeledContent("Route", value: route?.name ?? "Selected route")
            }
            LabeledContent("Location", value: locationStatus)
        } header: {
            Text("Ride readiness")
        } footer: {
            #if ALPHA2
            Text("Location is required for projection.")
            #else
            Text("QR pairing does not verify the Wi-Fi connection. Location is required for projection.")
            #endif
        }
        .onAppear { refreshAuthorization() }
        .onChange(of: phase) { _, next in
            if next == .active { refreshAuthorization() }
        }
    }

    private func refreshAuthorization() {
        authorization = CLLocationManager().authorizationStatus
    }
}
#endif
