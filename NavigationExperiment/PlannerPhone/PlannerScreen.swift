import SwiftUI
import NavPlanning
import PlannerState

@MainActor
struct PlannerScreen: View {
    @Bindable var model: PlannerModel
    var projectRoute: ((RouteModel) -> Void)? = nil
    #if NAV12
    var openDashboard: (() -> Void)? = nil
    var dashboardStatus = "Ready"
    var projecting = false
    var guiding = false
    var stopProjection: (() -> Void)? = nil
    var endGuidance: (() -> Void)? = nil
    #endif
    @FocusState private var searchFocused: Bool
    #if NAV6
    @State private var previewStreets = false
    #if NAV7
    @State private var nativeProbe = false
    #endif
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                #if NAV12
                DashboardHomeCard(rideStatus: dashboardStatus, projecting: projecting, guiding: guiding, open: openDashboard,
                                  stop: stopProjection, endGuidance: endGuidance)
                #else
                #if NAV6
                if model.destination == nil && model.query.isEmpty && !searchFocused {
                    #if NAV7
                    Button { nativeProbe = true } label: {
                        Label("Test locked map rendering", systemImage: "lock.iphone")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(PlannerStyle.mint)
                    .foregroundStyle(.black)
                    #endif
                    Button {
                        previewStreets = true
                    } label: {
                        HStack {
                            Label("Preview offline streets", systemImage: "map.fill")
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(PlannerStyle.mint)
                        .padding(14)
                        .background(PlannerStyle.mint.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
                    }
                }
                #endif
                #endif
                if !model.previewing {
                    if let destination = model.destination {
                        selectedDestination(destination)
                        #if NAV12
                        if !model.isDemo {
                            SaveDestinationMenu(model: model, destination: destination)
                        }
                        #endif
                    } else {
                        searchField
                    }
                    Text(model.isDemo
                         ? "Demo mode · Sample destinations and routes"
                         : "Apple Maps receives search queries and selected endpoints for route planning.")
                        .font(.footnote)
                        .foregroundStyle(PlannerStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let error = model.error {
                    PlannerMessage(text: error, retry: model.retry)
                }
                if model.busy || model.searching {
                    HStack(spacing: 10) {
                        ProgressView().tint(PlannerStyle.mint)
                        Text(model.busy ? "Preparing route…" : "Searching…")
                            .font(.subheadline)
                        Spacer()
                        if model.busy {
                            Button("Cancel") {
                                searchFocused = false
                                model.cancel()
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(PlannerStyle.mint)
                            .frame(minHeight: 44)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                if case let .ready(destination, routes, selectedIndex) = model.state {
                    routeContent(destination: destination, routes: routes, selectedIndex: selectedIndex)
                } else if !model.previewing && !model.busy && !model.searching && model.error == nil {
                    searchContent
                }
                #if NAV12
                advancedTools
                #endif
            }
            .padding(20)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        #if NAV6
        #if NAV7
        .sheet(isPresented: $nativeProbe) { NativeProbeView() }
        #if DEBUG && targetEnvironment(simulator)
        .task { nativeProbe = CommandLine.arguments.contains("-previewNative") }
        #endif
        #endif
        .sheet(isPresented: $previewStreets) { RoadDemo() }
        #if DEBUG && targetEnvironment(simulator)
        .task { previewStreets = CommandLine.arguments.contains("-previewStreets") }
        #endif
        #endif
        .scrollDismissesKeyboard(.interactively)
        .background(PlannerStyle.midnight.ignoresSafeArea())
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "location.north.line")
                .font(.system(size: 23, weight: .semibold))
                .foregroundStyle(PlannerStyle.midnight)
                .frame(width: 44, height: 44)
                .background(PlannerStyle.mint, in: RoundedRectangle(cornerRadius: 13))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("NAVIGATION")
                    .font(.caption2.weight(.bold))
                    .tracking(2)
                    .foregroundStyle(PlannerStyle.mint)
                Text("Ride planner")
                    .font(.title2.bold())
            }
            Spacer(minLength: 8)
            #if !NAV12
            Button {
                searchFocused = false
                model.toggleDemo()
            } label: {
                Label(model.isDemo ? "Demo" : "Live", systemImage: model.isDemo ? "sparkles" : "location.fill")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(PlannerStyle.panel, in: Capsule())
                    .overlay(Capsule().strokeBorder(PlannerStyle.line))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Planning mode")
            .accessibilityValue(model.isDemo ? "Demo" : "Live")
            .accessibilityHint("Switch between sample and live planning")
            #endif
        }
    }

    #if NAV12
    private var advancedTools: some View {
        DisclosureGroup("Advanced tools") {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    searchFocused = false
                    model.toggleDemo()
                } label: {
                    Label(model.isDemo ? "Switch to live planning" : "Use sample destinations",
                          systemImage: "arrow.triangle.2.circlepath")
                }
                #if NAV6
                Button("Preview offline streets") { previewStreets = true }
                #if NAV7
                Button("Test locked map rendering") { nativeProbe = true }
                #endif
                #endif
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(PlannerStyle.mint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
        }
        .font(.subheadline)
        .foregroundStyle(PlannerStyle.muted)
    }
    #endif

    private var searchField: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(PlannerStyle.mint)
                .accessibilityHidden(true)
            TextField("Search destinations", text: Binding(
                get: { model.query },
                set: { model.update($0) }
            ))
            .focused($searchFocused)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .onSubmit { searchFocused = false }
            if !model.query.isEmpty {
                Button {
                    model.update("")
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(PlannerStyle.muted)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .frame(minHeight: 56)
        .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(PlannerStyle.line))
    }

    private func selectedDestination(_ destination: Destination) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "mappin.circle.fill")
                .font(.title2)
                .foregroundStyle(PlannerStyle.mint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(destination.name).font(.headline)
                if let subtitle = destination.subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(PlannerStyle.muted)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            Button("Change") {
                searchFocused = false
                model.changeDestination()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(PlannerStyle.mint)
            .frame(minHeight: 44)
            .accessibilityHint("Return to destination results")
        }
        .padding(14)
        .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(PlannerStyle.line))
    }

    @ViewBuilder
    private var searchContent: some View {
        if !model.results.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                PlannerSectionTitle(title: model.isDemo ? "Sample destinations" : "Destinations")
                ForEach(model.results, id: \.self) { destination in
                    Button {
                        model.choose(destination)
                        searchFocused = false
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "mappin.circle.fill")
                                .font(.title2)
                                .foregroundStyle(PlannerStyle.mint)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(destination.name).font(.headline)
                                if let subtitle = destination.subtitle {
                                    Text(subtitle).font(.subheadline).foregroundStyle(PlannerStyle.muted)
                                }
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(PlannerStyle.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
            }
        } else if model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !model.isDemo {
            #if NAV12
            SavedPlacesView(model: model)
            #else
            PlannerLanding(isDemo: model.isDemo) {
                model.toggleDemo()
            }
            #endif
        } else if model.isDemo && model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("Demo mode · Sample destinations")
                .font(.subheadline)
                .foregroundStyle(PlannerStyle.muted)
        } else if !model.searching && model.error == nil {
            Text("No destinations found. Try a place name or address.")
                .font(.subheadline)
                .foregroundStyle(PlannerStyle.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
        }
    }

    private func routeContent(destination: Destination, routes: [RouteModel], selectedIndex: Int) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    PlannerSectionTitle(title: model.previewing ? "Steps preview" : "Route preview")
                    if model.previewing {
                        Text(destination.name).font(.title2.bold())
                        if let subtitle = destination.subtitle {
                            Text(subtitle)
                                .font(.subheadline)
                                .foregroundStyle(PlannerStyle.muted)
                        }
                    }
                }
                Spacer()
                Button(model.previewing ? "End preview" : "Cancel") {
                    searchFocused = false
                    model.cancel()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(PlannerStyle.mint)
                .frame(minHeight: 44)
            }
            if let origin = model.origin, routes.indices.contains(selectedIndex) {
                RoutePreviewMap(origin: origin, destination: destination, routes: routes,
                                selectedIndex: selectedIndex, onSelect: model.select)
                    .frame(height: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .accessibilityLabel("Route map")
            }
            if routes.indices.contains(selectedIndex) {
                if model.previewing {
                    PlannerSteps(route: routes[selectedIndex])
                } else {
                    PlannerRouteChoices(routes: routes, selectedIndex: selectedIndex, select: model.select)
                    if let projectRoute, !model.isDemo {
                        Button {
                            searchFocused = false
                            projectRoute(routes[selectedIndex])
                        } label: {
                            #if NAV12
                            Label(guiding ? "Replace dashboard route" :
                                    (projecting ? "Add guidance to dashboard" : "Set up dashboard guidance"),
                                  systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .foregroundStyle(PlannerStyle.midnight)
                                .background(PlannerStyle.mint, in: RoundedRectangle(cornerRadius: 15))
                            #elseif NAV4
                            Label("Send route to bike", systemImage: "motorcycle")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .foregroundStyle(PlannerStyle.midnight)
                                .background(PlannerStyle.mint, in: RoundedRectangle(cornerRadius: 15))
                            #else
                            Label("Test route on Mac", systemImage: "display")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .foregroundStyle(PlannerStyle.midnight)
                                .background(PlannerStyle.mint, in: RoundedRectangle(cornerRadius: 15))
                            #endif
                        }
                        .buttonStyle(.plain)
                    }
                    #if !NAV12
                    Button(action: model.startRide) {
                        Label(projectRoute == nil ? "Start Ride · Steps preview" : "Preview steps", systemImage: "play.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .foregroundStyle(PlannerStyle.midnight)
                            .background(PlannerStyle.mint, in: RoundedRectangle(cornerRadius: 15))
                    }
                    .buttonStyle(.plain)
                    Text(projectRoute == nil ? "Preview only. This does not start live navigation." : "Steps are a static preview. Only live routes can be projected.")
                        .font(.footnote)
                        .foregroundStyle(PlannerStyle.muted)
                    #endif
                }
            }
        }
    }
}
