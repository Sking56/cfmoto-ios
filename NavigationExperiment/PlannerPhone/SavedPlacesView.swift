#if NAV12
import SwiftUI
import NavPlanning
import PlannerState

@MainActor
struct SavedPlacesView: View {
    @Bindable var model: PlannerModel
    @State private var clearing = false

    var body: some View {
        if !model.isDemo {
            VStack(alignment: .leading, spacing: 12) {
                Text("Route preferences").font(.headline)
                Toggle("Avoid tolls", isOn: Binding(
                    get: { model.avoidances.tolls },
                    set: { var value = model.avoidances; value.tolls = $0; model.setAvoidances(value) }
                ))
                Toggle("Avoid highways", isOn: Binding(
                    get: { model.avoidances.highways },
                    set: { var value = model.avoidances; value.highways = $0; model.setAvoidances(value) }
                ))
                .disabled(model.previewing)
                Text("Avoidances are routing preferences. Some roads may still be needed.")
                    .font(.footnote).foregroundStyle(.secondary)

                Divider()
                Text("Saved places").font(.headline)
                shortcut("Home", icon: "house", destination: model.home, clear: { model.setHome(nil) })
                shortcut("Work", icon: "briefcase", destination: model.work, clear: { model.setWork(nil) })
                ForEach(model.savedPlaces, id: \.self) { place in
                    shortcut(place.name, icon: "bookmark", destination: place, clear: { model.removePlace(place) })
                }
                if !model.savedPlaces.isEmpty || model.home != nil || model.work != nil {
                    Button("Clear saved places", role: .destructive) { clearing = true }
                        .confirmationDialog("Remove all saved places, Home and Work?", isPresented: $clearing) {
                            Button("Remove saved places", role: .destructive) { model.clearSavedPlaces() }
                            Button("Cancel", role: .cancel) {}
                        }
                }

                Divider()
                Toggle("Remember recent destinations", isOn: Binding(
                    get: { model.rememberRecents }, set: { model.setRememberRecents($0) }
                ))
                Text("When enabled, successful destination selections are stored on this device.")
                    .font(.footnote).foregroundStyle(.secondary)
                ForEach(model.recentPlaces, id: \.self) { place in
                    shortcut(place.name, icon: "clock", destination: place, clear: { model.removeRecent(place) })
                }
                if !model.recentPlaces.isEmpty {
                    Button("Clear recents", role: .destructive) { model.clearRecents() }
                }
                if let error = model.placesError {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
            }
            .tint(PlannerStyle.mint)
        }
    }

    private func shortcut(_ title: String, icon: String, destination: Destination?, clear: @escaping () -> Void) -> some View {
        HStack {
            if let destination {
                Button { model.choose(destination) } label: {
                    Label {
                        VStack(alignment: .leading) {
                            Text(title)
                            if title != destination.name { Text(destination.name).font(.caption).foregroundStyle(.secondary) }
                            if let subtitle = destination.subtitle {
                                Text(subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } icon: { Image(systemName: icon) }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                Button(role: .destructive, action: clear) {
                    Image(systemName: "minus.circle").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Remove \(title)")
            } else {
                Label("\(title) · Set from a destination’s save menu", systemImage: icon)
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(minHeight: 44, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }
}

@MainActor
struct SaveDestinationMenu: View {
    @Bindable var model: PlannerModel
    let destination: Destination

    var body: some View {
        if !model.isDemo {
            Menu {
                if model.savedPlaces.contains(destination) {
                    Button("Remove from saved places", role: .destructive) { model.removePlace(destination) }
                } else {
                    Button("Save place", systemImage: "bookmark") { model.savePlace(destination) }
                }
                Button("Set as Home", systemImage: "house") { model.setHome(destination) }
                Button("Set as Work", systemImage: "briefcase") { model.setWork(destination) }
            } label: {
                Label("Save destination", systemImage: "bookmark")
            }
        }
    }
}
#endif
