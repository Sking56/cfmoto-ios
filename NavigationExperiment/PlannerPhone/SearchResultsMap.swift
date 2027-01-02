#if NAV13
import MapKit
import NavPlanning
import SwiftUI

/// Browses supplied results without requesting location or performing searches.
struct SearchResultsMap: View {
    let results: [Destination]
    let distance: (Destination) -> String?
    let choose: (Destination) -> Void

    @State private var selected = 0
    @State private var position: MapCameraPosition = .automatic

    private var drawingOrder: [Int] {
        results.indices.filter { $0 != selected } + results.indices.filter { $0 == selected }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if results.isEmpty {
                Text("No destinations to show.")
                    .font(.subheadline)
                    .foregroundStyle(PlannerStyle.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            } else {
                Map(position: $position) {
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
                .overlay(alignment: .topTrailing) {
                    Button {
                        position = .automatic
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
        .onChange(of: results) { _, _ in
            selected = 0
            position = .automatic
        }
    }

    private func centerSelection() {
        guard results.indices.contains(selected) else { return }
        let center = results[selected].coordinate.searchMapCoordinate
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
