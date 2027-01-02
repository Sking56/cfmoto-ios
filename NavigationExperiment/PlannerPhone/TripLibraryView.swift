#if NAV16
import Foundation
import NavPlanning
import PlannerState
import SwiftUI

/// Saved trips are edited only while parked with no active trip.
@MainActor
struct TripLibraryView: View {
    let trip: TripPlan
    let locked: Bool
    let onLoad: () -> Void

    @State private var library: TripLibrary?

    private var editable: Bool { !locked && !trip.active }

    var body: some View {
        Button {
            guard editable else { return }
            library = TripLibrary()
        } label: {
            Label("Trip library", systemImage: "books.vertical")
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
        }
        .buttonStyle(.bordered)
        .tint(PlannerStyle.mint)
        .disabled(!editable)
        .sheet(isPresented: Binding(get: { library != nil }, set: { if !$0 { library = nil } })) {
            if let library {
                LibrarySheet(library: library, trip: trip, locked: locked, onLoad: onLoad)
            }
        }
    }
}

@MainActor
private struct LibrarySheet: View {
    let library: TripLibrary
    let trip: TripPlan
    let locked: Bool
    let onLoad: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var pending: Action?
    @State private var saved = false

    private enum Action {
        case load(UUID)
        case delete(UUID)
    }

    private var editable: Bool { !locked && !trip.active }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if trip.stops.isEmpty {
                        Text("Add stops in the planner to save a new trip.")
                            .font(.footnote).foregroundStyle(PlannerStyle.muted)
                    } else {
                        PlannerSectionTitle(title: "Save current trip")
                        TextField("Trip name", text: $name)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.words)
                            .disabled(!editable)
                        Button {
                            guard editable, !trip.stops.isEmpty, !trimmedName.isEmpty else { return }
                            saved = library.save(name: trimmedName, stops: trip.stops)
                            if saved { name = "" }
                        } label: {
                            Label("Save named trip", systemImage: "bookmark")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(PlannerStyle.mint)
                        .foregroundStyle(PlannerStyle.midnight)
                        .disabled(!editable || trip.stops.isEmpty || trimmedName.isEmpty)
                        if saved {
                            Label("Trip saved", systemImage: "checkmark.circle")
                                .font(.footnote).foregroundStyle(PlannerStyle.mint)
                        }
                    }
                    Divider()
                    PlannerSectionTitle(title: "Saved trips")
                    if library.trips.isEmpty {
                        Text("No saved trips yet.")
                            .font(.subheadline).foregroundStyle(PlannerStyle.muted)
                    }
                    ForEach(library.trips) { savedTrip in
                        VStack(alignment: .leading, spacing: 8) {
                            DisclosureGroup {
                                ForEach(savedTrip.stops.indices, id: \.self) { index in
                                    let stop = savedTrip.stops[index]
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(index + 1). \(stop.name)").font(.subheadline)
                                        if let subtitle = stop.subtitle, !subtitle.isEmpty {
                                            Text(subtitle).font(.caption).foregroundStyle(PlannerStyle.muted)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 3)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(savedTrip.name).font(.headline)
                                    Text("\(savedTrip.stops.count) stops")
                                        .font(.caption).foregroundStyle(PlannerStyle.muted)
                                }
                            }
                            HStack {
                                Button {
                                    guard editable else { return }
                                    if trip.stops.isEmpty { load(savedTrip.id) }
                                    else { pending = .load(savedTrip.id) }
                                } label: {
                                    Label("Load", systemImage: "arrow.down.to.line")
                                        .frame(minHeight: 44)
                                }
                                .buttonStyle(.bordered)
                                Spacer()
                                Button(role: .destructive) {
                                    guard editable else { return }
                                    pending = .delete(savedTrip.id)
                                } label: {
                                    Image(systemName: "trash").frame(width: 44, height: 44)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Delete \(savedTrip.name)")
                            }
                            .disabled(!editable)
                        }
                        .padding(16)
                        .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(PlannerStyle.line))
                    }
                    if let issue = library.issue {
                        Text(issue).font(.footnote).foregroundStyle(.orange)
                    }
                    Text("Saved trip names and stops stay on this device. Load and edit trips while parked. Loading does not start guidance.")
                        .font(.footnote).foregroundStyle(PlannerStyle.muted)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(PlannerStyle.midnight.ignoresSafeArea())
            .navigationTitle("Trip library")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .alert(title, isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                   presenting: pending) { action in
                switch action {
                case .load(let id):
                    Button("Replace trip") { load(id) }
                case .delete(let id):
                    Button("Delete trip", role: .destructive) {
                        if editable { saved = false; _ = library.delete(id: id) }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { action in
                switch action {
                case .load: Text("This replaces the stops in the current plan.")
                case .delete: Text("This removes the saved trip from this device.")
                }
            }
        }
        .tint(PlannerStyle.mint)
        .preferredColorScheme(.dark)
        .onChange(of: name) { _, value in if !value.isEmpty { saved = false } }
    }

    private var title: String {
        switch pending {
        case .load: "Replace the current trip?"
        case .delete: "Delete saved trip?"
        case nil: ""
        }
    }

    private func load(_ id: UUID) {
        guard editable, let savedTrip = library.trips.first(where: { $0.id == id }),
              trip.load(savedTrip.stops) else { return }
        onLoad()
        dismiss()
    }
}
#endif
