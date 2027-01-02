import SwiftUI
import NavPlanning
import PlannerState

@MainActor
struct PlannerScreen: View {
    @Bindable var model: PlannerModel
    #if NAV15
    @Environment(BikeRideModel.self) private var tripRide
    private func canProject(_ destination: Destination) -> Bool {
        let plan = tripRide.trip
        return !tripRide.tripLocked && (plan.stops.isEmpty || plan.stops.first == destination ||
            (plan.active && plan.stops.count == 1 && guiding))
    }
    #else
    private func canProject(_ destination: Destination) -> Bool { true }
    #endif
    var projectRoute: ((RouteModel) -> Void)? = nil
    #if NAV12
    var openDashboard: (() -> Void)? = nil
    var dashboardStatus = "Ready"
    var projecting = false
    var guiding = false
    var stopProjection: (() -> Void)? = nil
    var endGuidance: (() -> Void)? = nil
    var returnHome: (() -> Void)? = nil
    var canReturnHome = false
    #endif
    #if NAV13
    @State private var showResultsMap = false
    @State private var searchOrigin = SearchDistanceOrigin()
    @Environment(\.metricPlannerDistances) private var metric
    @Environment(\.scenePhase) private var searchPhase
    #endif
    #if NAV14
    @State private var nearestFirst = false
    #endif
    @FocusState private var searchFocused: Bool
    #if NAV6 && !ALPHA2
    @State private var previewStreets = false
    #if NAV7
    @State private var nativeProbe = false
    #endif
    #endif

    private func updateSearch(_ text: String) {
        #if NAV15
        model.update(text, near: searchOrigin.coordinate)
        #else
        model.update(text)
        #endif
    }

    private var searchDisclosure: String {
        #if NAV15
        "Apple Maps receives search queries, the nearby area when available, and route endpoints."
        #else
        "Apple Maps receives search queries and selected endpoints for route planning."
        #endif
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                #if NAV12
                if projecting || model.destination != nil || (model.query.isEmpty && model.results.isEmpty) {
                    DashboardHomeCard(rideStatus: dashboardStatus, projecting: projecting, guiding: guiding, open: openDashboard,
                                      stop: stopProjection, endGuidance: endGuidance)
                }
                #else
                #if NAV6 && !ALPHA2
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
                        #if NAV14
                        if model.searchCenter != nil {
                            HStack {
                                Label("Area search", systemImage: "scope")
                                Spacer()
                                Button("Clear area") { model.clearSearchCenter() }
                                    .tint(PlannerStyle.mint)
                            }.font(.subheadline)
                        }
                        #endif
                    }
                    Text(model.isDemo
                         ? "Demo mode · Sample destinations and routes"
                         : searchDisclosure)
                        .font(.footnote)
                        .foregroundStyle(PlannerStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                #if NAV16
                if !model.isDemo, !tripRide.trip.active, model.destination == nil, model.query.isEmpty {
                    TripLibraryView(trip: tripRide.trip, locked: tripRide.tripLocked) {
                        searchFocused = false
                        model.cancel()
                    }
                }
                #endif
                #if NAV15
                if !model.isDemo && (model.destination != nil || (model.query.isEmpty && !tripRide.trip.stops.isEmpty)) {
                    TripPanel(ride: tripRide, planner: model, endGuidance: { endGuidance?() })
                }
                #endif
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
                #if NAV15
                if !model.isDemo && model.destination == nil && !model.query.isEmpty && !tripRide.trip.stops.isEmpty {
                    TripPanel(ride: tripRide, planner: model, endGuidance: { endGuidance?() })
                }
                #endif
                #if NAV12
                advancedTools
                #endif
            }
            .padding(20)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        #if NAV6 && !ALPHA2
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
        #if NAV13
        .onChange(of: needsDistance, initial: true) { _, needed in
            if needed { searchOrigin.refresh() } else { searchOrigin.cancel() }
        }
        #if NAV15
        .onChange(of: searchOrigin.coordinate) { _, fix in
            if let fix, needsDistance { model.biasIfUnscoped(fix) }
        }
        #endif
        .onDisappear { searchOrigin.cancel() }
        #if DEBUG && targetEnvironment(simulator)
        .task {
            let args = CommandLine.arguments
            if args.contains("-previewSearch") && !model.isDemo {
                model.toggleDemo()
                showResultsMap = args.contains("-previewPins")
            }
        }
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
            #if NAV13
            if let returnHome {
                Button(action: returnHome) {
                    Label("Home", systemImage: "house").frame(minHeight: 44)
                }
                .tint(PlannerStyle.mint)
                .disabled(!canReturnHome)
                .accessibilityHint("Stop projection and finish pairing before changing modes.")
            }
            #elseif !NAV12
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
    @ViewBuilder private var advancedTools: some View {
        #if ALPHA2
        if !projecting && !model.busy && !model.searching && (model.isDemo || model.query.isEmpty && model.destination == nil && tripRide.trip.stops.isEmpty) {
            Button {
                searchFocused = false
                model.toggleDemo()
            } label: {
                Label(model.isDemo ? "Return to live planning" : "Try a sample route",
                      systemImage: "map")
                    .frame(minHeight: 44)
            }
            .foregroundStyle(PlannerStyle.mint)
        }
        #else
        DisclosureGroup("Advanced tools") {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    searchFocused = false
                    model.toggleDemo()
                } label: {
                    Label(model.isDemo ? "Switch to live planning" : "Use sample destinations",
                          systemImage: "arrow.triangle.2.circlepath")
                }
                #if NAV6 && !ALPHA2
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
        #endif
    }
    #endif

    private var searchField: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(PlannerStyle.mint)
                .accessibilityHidden(true)
            TextField("Search destinations", text: Binding(
                get: { model.query },
                set: updateSearch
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

    private func chooseResult(_ destination: Destination) {
        guard model.destination == nil, model.results.contains(destination) else { return }
        searchFocused = false
        model.choose(destination)
    }

    #if NAV13
    private func resultDistance(_ destination: Destination) -> String? {
        let origin = model.isDemo ? model.sampleSearchOrigin : searchOrigin.coordinate
        return SearchDistance.label(from: origin, to: destination.coordinate, metric: metric)
    }

    private var needsDistance: Bool {
        guard searchPhase == .active, !model.isDemo, model.destination == nil else { return false }
        #if NAV15
        return !model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        #else
        return !model.results.isEmpty
        #endif
    }
    #endif

    private var displayedResults: [Destination] {
        #if NAV14
        if nearestFirst { return ResultOrdering.nearest(model.results, to: distanceOrigin) }
        #endif
        return model.results
    }

    #if NAV14
    private var distanceOrigin: RouteCoordinate? {
        model.isDemo ? model.sampleSearchOrigin : searchOrigin.coordinate
    }

    #if NAV15
    private var areaAction: ((SearchArea) -> Void)? {
        guard !model.isDemo else { return nil }
        return { model.searchViewport($0) }
    }

    private var destinationMap: some View {
        SearchResultsMap(results: displayedResults, distance: resultDistance, choose: chooseResult,
                         origin: distanceOrigin, searchArea: areaAction, searchedArea: model.searchedArea)
            .id(model.results)
    }
    #else
    private var areaAction: ((RouteCoordinate) -> Void)? {
        guard !model.isDemo else { return nil }
        return { center in model.searchArea(center) }
    }

    private var destinationMap: some View {
        SearchResultsMap(results: displayedResults, distance: resultDistance, choose: chooseResult,
                         origin: distanceOrigin, searchArea: areaAction)
            .id(model.results)
    }

    #endif
    @ViewBuilder private var searchHeading: some View {
        HStack {
            PlannerSectionTitle(title: model.isDemo ? "Sample destinations" : "Destinations")
            Spacer()
            if distanceOrigin != nil && model.results.count > 1 {
                Menu {
                    Picker("Sort destinations", selection: $nearestFirst) {
                        Text("Best match").tag(false)
                        Text("Nearest first").tag(true)
                    }
                } label: {
                    Label(nearestFirst ? "Nearest first" : "Best match", systemImage: "arrow.up.arrow.down")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(PlannerStyle.mint)
                        .frame(minHeight: 44)
                }
            }
        }
    }
    #endif

    private var resultRows: some View {
        ForEach(Array(displayedResults.enumerated()), id: \.offset) { index, destination in
            Button {
                chooseResult(destination)
            } label: {
                HStack(spacing: 12) {
                    #if NAV13
                    Text(String(index + 1))
                        .font(.subheadline.bold().monospacedDigit())
                        .foregroundStyle(PlannerStyle.midnight)
                        .frame(minWidth: 30, minHeight: 30)
                        .background(PlannerStyle.mint, in: Circle())
                    #else
                    Image(systemName: "mappin.circle.fill")
                        .font(.title2)
                        .foregroundStyle(PlannerStyle.mint)
                    #endif
                    VStack(alignment: .leading, spacing: 4) {
                        Text(destination.name).font(.headline)
                        if let subtitle = destination.subtitle {
                            Text(subtitle).font(.subheadline).foregroundStyle(PlannerStyle.muted)
                        }
                    }
                    #if NAV13
                    if let label = resultDistance(destination) {
                        Text(label).font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(PlannerStyle.mint)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    #endif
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

    private var browsingResults: Bool {
        #if NAV15
        return !model.results.isEmpty || model.searchedArea != nil
        #else
        return !model.results.isEmpty
        #endif
    }

    @ViewBuilder
    private var searchContent: some View {
        if browsingResults {
            VStack(alignment: .leading, spacing: 10) {
                #if NAV14
                searchHeading
                #else
                PlannerSectionTitle(title: model.isDemo ? "Sample destinations" : "Destinations")
                #endif
                #if NAV13
                Picker("Display destinations", selection: $showResultsMap) {
                    Label("List", systemImage: "list.bullet").tag(false)
                    Label("Map", systemImage: "map").tag(true)
                }
                .pickerStyle(.segmented)
                .onChange(of: showResultsMap) { _, _ in searchFocused = false }
                #if NAV15
                if model.results.isEmpty {
                    Text("No matches in this area. Move the map or zoom out and search again.")
                        .font(.subheadline).foregroundStyle(PlannerStyle.muted)
                }
                if let origin = distanceOrigin, !model.isDemo, model.searchCenter != nil {
                    Button("Search near me", systemImage: "location") { model.searchArea(origin) }
                        .tint(PlannerStyle.mint)
                }
                #endif
                if model.isDemo || searchOrigin.coordinate != nil {
                    Text("Approximate straight-line distances")
                        .font(.footnote).foregroundStyle(PlannerStyle.muted)
                } else if !model.isDemo {
                    Button("Show distances from my location", systemImage: "location") {
                        searchFocused = false
                        searchOrigin.requestDistances()
                    }
                    .font(.subheadline).tint(PlannerStyle.mint)
                    if let message = searchOrigin.message {
                        Text(message).font(.footnote).foregroundStyle(PlannerStyle.muted)
                    }
                }
                if showResultsMap {
                    #if NAV14
                    destinationMap
                    #else
                    SearchResultsMap(results: model.results, distance: resultDistance, choose: chooseResult)
                        .id(model.results)
                    #endif
                } else {
                    resultRows
                }
                #else
                resultRows
                #endif
            }
        } else if model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !model.isDemo {
            #if NAV12
            #if NAV14
            if model.query.isEmpty {
                NearbySearch(model: model) { searchFocused = false }
            }
            #endif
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
            #if NAV15
            if distanceOrigin == nil && !model.isDemo {
                Button("Use my location", systemImage: "location") { searchOrigin.requestDistances() }
                if let message = searchOrigin.message { Text(message).font(.footnote) }
            }
            #endif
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
                    #if NAV16
                    if !model.isDemo, guiding, tripRide.trip.canDetour(to: destination),
                       let previous = tripRide.trip.stops.first {
                        Button {
                            guard tripRide.trip.stops.first == previous else { return }
                            tripRide.setGuidance(routes[selectedIndex], destination: destination,
                                                 avoidances: model.avoidances, detour: true)
                            if tripRide.changingGuidance { model.cancel() }
                        } label: {
                            Label("Visit before \(previous.name)", systemImage: "arrow.turn.up.right")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent).tint(PlannerStyle.mint)
                        .foregroundStyle(PlannerStyle.midnight).disabled(tripRide.tripLocked)
                        Text("Guidance switches to this stop, then resumes your original trip.")
                            .font(.footnote).foregroundStyle(PlannerStyle.muted)
                    }
                    #endif
                    if let projectRoute, !model.isDemo, canProject(destination) {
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
