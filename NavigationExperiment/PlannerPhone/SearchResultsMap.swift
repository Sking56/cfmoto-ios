#if NAV13 || NAV14
import CoreLocation
import MapKit
import NavPlanning
import SwiftUI

/// Browses supplied results without requesting location or performing searches.
struct SearchResultsMap: View {
    let results: [Destination]
    let distance: (Destination) -> String?
    let choose: (Destination) -> Void
    #if NAV14
    var origin: RouteCoordinate? = nil
    #if NAV15
    var searchArea: ((SearchArea) -> Void)? = nil
    var searchedArea: SearchArea? = nil
    private typealias AreaSelection = SearchArea
    @State private var cameraSpan: MKCoordinateSpan?
    #else
    var searchArea: ((RouteCoordinate) -> Void)? = nil
    private typealias AreaSelection = RouteCoordinate
    #endif

    @State private var areaCenter: AreaSelection?
    @State private var cameraCenter: CLLocationCoordinate2D?
    #endif

    // A distance fix can arrive or expire after the rider picks a pin.
    // Keep that place selected even if its ordinal changes.
    @State private var highlighted: Destination?
    private var selected: Int {
        get { highlighted.flatMap { results.firstIndex(of: $0) } ?? 0 }
        nonmutating set {
            if results.indices.contains(newValue) { highlighted = results[newValue] }
        }
    }
    @State private var position: MapCameraPosition = .automatic

    private var drawingOrder: [Int] {
        results.indices.filter { $0 != selected } + results.indices.filter { $0 == selected }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if results.isEmpty && !showEmptyMap {
                Text("No destinations to show.")
                    .font(.subheadline)
                    .foregroundStyle(PlannerStyle.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            } else {
                Map(position: $position) {
                    #if NAV14
                    if let origin = nearbyOrigin {
                        Annotation("Your location", coordinate: origin.searchMapCoordinate, anchor: .center) {
                            ZStack {
                                Circle().fill(.blue.opacity(0.22)).frame(width: 32, height: 32)
                                Circle().fill(.blue).frame(width: 16, height: 16)
                                    .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                            }
                            .accessibilityLabel("Your location")
                        }
                    }
                    #endif
                    ForEach(drawingOrder, id: \.self) { index in
                        Annotation("\(index + 1). \(results[index].name)",
                                   coordinate: results[index].coordinate.searchMapCoordinate,
                                   anchor: .center) {
                            Button {
                                selected = index
                            } label: {
                                Text("\(index + 1)")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(index == selected ? PlannerStyle.midnight : .white)
                                    .frame(width: index == selected ? 36 : 30, height: index == selected ? 36 : 30)
                                    .background(index == selected ? PlannerStyle.mint : PlannerStyle.panel, in: Circle())
                                    .overlay(Circle().strokeBorder(index == selected ? .white : PlannerStyle.mint, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Result \(index + 1), \(results[index].name)")
                            .accessibilityAddTraits(index == selected ? .isSelected : [])
                        }
                    }
                }
                .mapStyle(.standard(elevation: .flat, emphasis: .muted))
                .environment(\.colorScheme, .dark)
                .frame(height: 280)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                #if NAV14
                .onMapCameraChange(frequency: .onEnd) { context in
                    let center = context.region.center
                    guard position.positionedByUser, let previous = cameraCenter else {
                        cameraCenter = center
                        #if NAV15
                        cameraSpan = context.region.span
                        #endif
                        areaCenter = nil
                        return
                    }
                    let moved = CLLocation(latitude: center.latitude, longitude: center.longitude)
                        .distance(from: CLLocation(latitude: previous.latitude, longitude: previous.longitude))
                    let threshold = max(30, context.region.span.latitudeDelta * 111_000 * 0.02)
                    #if NAV15
                    let zoomed = cameraSpan.map {
                        abs(context.region.span.latitudeDelta - $0.latitudeDelta) > max(0.000001, $0.latitudeDelta * 0.05) ||
                        abs(context.region.span.longitudeDelta - $0.longitudeDelta) > max(0.000001, $0.longitudeDelta * 0.05)
                    } ?? false
                    if (moved > threshold || zoomed),
                       let coordinate = try? RouteCoordinate(latitude: center.latitude, longitude: center.longitude) {
                        areaCenter = SearchArea(center: coordinate,
                                                latitudeDelta: context.region.span.latitudeDelta,
                                                longitudeDelta: context.region.span.longitudeDelta)
                    } else {
                        areaCenter = nil
                    }
                    #else
                    areaCenter = moved > threshold
                        ? try? RouteCoordinate(latitude: center.latitude, longitude: center.longitude)
                        : nil
                    #endif
                }
                .overlay(alignment: .bottom) {
                    if let center = areaCenter, let searchArea {
                        Button {
                            areaCenter = nil
                            searchArea(center)
                        } label: {
                            Label("Search this area", systemImage: "magnifyingglass")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(PlannerStyle.midnight)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .background(PlannerStyle.mint, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(12)
                    }
                }
                .onAppear { restoreSearchOrFit() }
                #endif
                .overlay(alignment: .topTrailing) {
                    Button {
                        #if NAV14
                        #if NAV15
                        if results.isEmpty { restoreSearchOrFit() } else { fitResults() }
                        #else
                        fitResults()
                        #endif
                        #else
                        position = .automatic
                        #endif
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(PlannerStyle.mint)
                            .frame(width: 44, height: 44)
                            .background(PlannerStyle.midnight, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Recenter to all results")
                    .padding(10)
                }

                if results.indices.contains(selected) {
                    let destination = results[selected]
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("RESULT \(selected + 1) OF \(results.count)")
                                .font(.caption2.weight(.bold))
                                .tracking(1.2)
                                .foregroundStyle(PlannerStyle.mint)
                            Spacer()
                            // These controls also make overlapping pins individually reachable.
                            Button {
                                selected -= 1
                                centerSelection()
                            } label: {
                                Image(systemName: "chevron.left")
                                    .frame(width: 44, height: 44)
                            }
                            .disabled(selected == 0)
                            .accessibilityLabel("Previous result")
                            Button {
                                selected += 1
                                centerSelection()
                            } label: {
                                Image(systemName: "chevron.right")
                                    .frame(width: 44, height: 44)
                            }
                            .disabled(selected == results.count - 1)
                            .accessibilityLabel("Next result")
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(destination.name)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(.white)
                                .accessibilityAddTraits(.isHeader)
                            if let address = destination.subtitle, !address.isEmpty {
                                Text(address).font(.subheadline).foregroundStyle(PlannerStyle.muted)
                            }
                            if let value = distance(destination), !value.isEmpty {
                                Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(PlannerStyle.mint)
                            }
                        }
                        Button {
                            choose(destination)
                        } label: {
                            Label("Choose destination", systemImage: "arrow.right")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(PlannerStyle.mint)
                        .foregroundStyle(PlannerStyle.midnight)
                    }
                    .tint(PlannerStyle.mint)
                    .padding(16)
                    .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 18))
                }
            }
        }
        #if NAV15
        .onChange(of: searchedRegionValues) { _, _ in
            if searchedArea != nil { restoreSearchOrFit() }
        }
        #endif
        .onChange(of: results) { previous, current in
            guard Set(previous) != Set(current) else { return }
            highlighted = nil
            #if NAV14
            restoreSearchOrFit()
            #else
            position = .automatic
            #endif
        }
    }

    #if NAV14
    #if NAV15
    private var searchedRegionValues: [Double] {
        guard let area = searchedArea else { return [] }
        return [area.center.latitude, area.center.longitude, area.latitudeDelta, area.longitudeDelta]
    }
    #endif

    private var showEmptyMap: Bool {
        #if NAV15
        return searchedArea != nil
        #else
        return false
        #endif
    }

    private func restoreSearchOrFit() {
        #if NAV15
        if let area = searchedArea {
            areaCenter = nil
            cameraCenter = area.center.searchMapCoordinate
            position = .region(MKCoordinateRegion(center: area.center.searchMapCoordinate,
                                                 span: MKCoordinateSpan(latitudeDelta: area.latitudeDelta,
                                                                        longitudeDelta: area.longitudeDelta)))
            return
        }
        #endif
        fitResults()
    }

    // Keep a distant location out of the map and out of the results fit.
    private var nearbyOrigin: RouteCoordinate? {
        guard let origin else { return nil }
        let location = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
        return results.contains {
            location.distance(from: CLLocation(latitude: $0.coordinate.latitude,
                                               longitude: $0.coordinate.longitude)) <= 20_000
        } ? origin : nil
    }

    private func fitResults() {
        areaCenter = nil
        cameraCenter = nil
        let points = results.map { MKMapPoint($0.coordinate.searchMapCoordinate) }
        guard let first = points.first else {
            position = .automatic
            return
        }
        // Unwrap around the first result to keep a date-line search compact.
        let world = MKMapRect.world.size.width
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in points.dropFirst() {
            var x = point.x
            if x - first.x > world / 2 { x -= world }
            if x - first.x < -world / 2 { x += world }
            minX = min(minX, x)
            maxX = max(maxX, x)
            minY = min(minY, point.y)
            maxY = max(maxY, point.y)
        }
        let width = max(8_000, (maxX - minX) * 1.35)
        let height = max(8_000, (maxY - minY) * 1.35)
        let middleX = (minX + maxX) / 2
        let wrappedX = middleX - floor(middleX / world) * world
        cameraCenter = MKMapPoint(x: wrappedX, y: (minY + maxY) / 2).coordinate
        position = .rect(MKMapRect(x: (minX + maxX - width) / 2, y: (minY + maxY - height) / 2,
                                   width: width, height: height))
    }
    #endif

    #if !NAV14
    private var showEmptyMap: Bool { false }
    #endif

    private func centerSelection() {
        guard results.indices.contains(selected) else { return }
        let center = results[selected].coordinate.searchMapCoordinate
        #if NAV14
        areaCenter = nil
        cameraCenter = center
        #endif
        position = .region(MKCoordinateRegion(center: center,
                                              span: MKCoordinateSpan(latitudeDelta: 0.03, longitudeDelta: 0.03)))
    }
}

private extension RouteCoordinate {
    var searchMapCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
#endif
