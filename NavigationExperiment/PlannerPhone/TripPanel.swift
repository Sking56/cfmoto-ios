#if NAV15
import SwiftUI
import NavPlanning
import PlannerState

struct TripPanel: View {
    let ride: BikeRideModel
    let planner: PlannerModel
    let endGuidance: () -> Void

    private var trip: TripPlan { ride.trip }

    #if ALPHA2
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let destination = planner.destination, !planner.previewing {
                #if NAV16
                if let first = trip.stops.first, (!trip.active || trip.stops.count > 1),
                   (trip.active ? trip.stops[1] : first).coordinate != destination.coordinate,
                   first.coordinate != destination.coordinate {
                    Button {
                        guard !ride.tripLocked, trip.insertNext(destination) else { return }
                        planner.cancel()
                    } label: {
                        Label(trip.active ? "Queue after current stop" : "Make first stop", systemImage: "text.insert")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered).tint(PlannerStyle.mint)
                    .disabled(ride.tripLocked)
                    .accessibilityHint("Changes stop order without replacing current guidance.")
                }
                #endif
                if trip.stops.last?.coordinate != destination.coordinate {
                    Button {
                        guard !ride.tripLocked, trip.append(destination) else { return }
                        planner.cancel()
                    } label: {
                        Label(trip.active ? "Add to end of trip" : "Add to trip", systemImage: "text.badge.plus")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered).tint(PlannerStyle.mint)
                    .disabled(ride.tripLocked)
                    .accessibilityHint("Queues this stop after the existing stops without changing current guidance.")
                    if ride.guiding && trip.canDetour(to: destination) {
                        Text("To go here first, choose Visit before in the route options.")
                            .font(.footnote).foregroundStyle(PlannerStyle.muted)
                    }
                }
            }
            if let issue = trip.issue {
                Label(issue, systemImage: "exclamationmark.circle")
                    .font(.subheadline).foregroundStyle(.orange)
            }
            if !trip.stops.isEmpty {
                TripStopsView(stops: trip.stops, active: trip.active, locked: ride.tripLocked,
                              move: { _ = trip.move($0, $1) }, remove: { _ = trip.remove($0) },
                              skip: ride.skipStop, clear: trip.clear)
                if !trip.active, let first = trip.stops.first, first != planner.destination {
                    Button("Preview first leg", systemImage: "arrow.triangle.turn.up.right.diamond") {
                        planner.choose(first)
                    }
                    .buttonStyle(.borderedProminent).tint(PlannerStyle.mint)
                    .foregroundStyle(PlannerStyle.midnight)
                    .disabled(ride.tripLocked)
                }
                if trip.active && !ride.guiding {
                    NextLegStatus(ride: ride)
                    Button("End trip and keep map", action: endGuidance)
                        .disabled(ride.tripLocked)
                }
                Text("Manage stops while parked. Directions to each next stop use your location.")
                    .font(.footnote).foregroundStyle(PlannerStyle.muted)
            }
        }
    }
    #else
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let destination = planner.destination, !planner.previewing {
                #if NAV16
                if let first = trip.stops.first, (!trip.active || trip.stops.count > 1),
                   (trip.active ? trip.stops[1] : first).coordinate != destination.coordinate,
                   first.coordinate != destination.coordinate {
                    Button {
                        guard !ride.tripLocked, trip.insertNext(destination) else { return }
                        planner.cancel()
                    } label: {
                        Label(trip.active ? "Insert after current stop" : "Make first stop", systemImage: "text.insert")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered).tint(PlannerStyle.mint).disabled(ride.tripLocked)
                }
                #endif
                if trip.stops.last?.coordinate != destination.coordinate {
                    Button {
                        guard !ride.tripLocked, trip.append(destination) else { return }
                        planner.cancel()
                    } label: {
                        Label(trip.active ? "Add stop to ride" : "Add to trip", systemImage: "plus.circle")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered).tint(PlannerStyle.mint)
                    .disabled(ride.tripLocked)
                }
            }
            if let issue = trip.issue { Text(issue).foregroundStyle(.orange) }
            if !trip.stops.isEmpty {
                TripStopsView(stops: trip.stops, active: trip.active, locked: ride.tripLocked,
                              move: { _ = trip.move($0, $1) }, remove: { _ = trip.remove($0) },
                              skip: ride.skipStop, clear: trip.clear)
                if !trip.active, let first = trip.stops.first, first != planner.destination {
                    Button("Preview first leg", systemImage: "arrow.triangle.turn.up.right.diamond") {
                        planner.choose(first)
                    }
                    .buttonStyle(.borderedProminent).tint(PlannerStyle.mint)
                    .foregroundStyle(PlannerStyle.midnight)
                    .disabled(ride.tripLocked)
                }
                if trip.active && !ride.guiding {
                    NextLegStatus(ride: ride)
                    Button("End trip and keep map", action: endGuidance)
                        .disabled(ride.tripLocked)
                }
                Text("Search to add stops while parked. Each next leg uses your location and the next stop to request directions from Apple Maps.")
                    .font(.footnote).foregroundStyle(PlannerStyle.muted)
            }
        }
    }
    #endif
}

struct NextLegStatus: View {
    let ride: BikeRideModel
    var body: some View {
        if ride.awaitingFix {
            Label("Waiting for GPS for the next stop", systemImage: "location")
        } else if ride.nextLeg.busy {
            ProgressView("Getting directions to the next stop…")
        } else if !ride.guiding && ride.trip.active && !ride.changingGuidance {
            if let issue = ride.nextLeg.issue { Text(issue).foregroundStyle(.orange) }
            Button("Retry next leg", systemImage: "arrow.clockwise", action: ride.retryLeg)
                .disabled(ride.tripLocked)
        }
    }
}
#endif
