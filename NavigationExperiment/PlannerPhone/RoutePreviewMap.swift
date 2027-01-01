import MapKit
import NavPlanning
import SwiftUI

struct RoutePreviewMap: View {
    let origin: RouteCoordinate
    let destination: Destination
    let routes: [RouteModel]
    let selectedIndex: Int
    let onSelect: (Int) -> Void

    @State private var position: MapCameraPosition = .automatic

    private let mint = Color(red: 73 / 255.0, green: 235 / 255.0, blue: 205 / 255.0)
    private let midnight = Color(red: 9 / 255.0, green: 19 / 255.0, blue: 24 / 255.0)

    private var drawingOrder: [Int] {
        routes.indices.filter { $0 != selectedIndex } +
            routes.indices.filter { $0 == selectedIndex }
    }

    var body: some View {
        MapReader { proxy in
            Map(position: $position) {
                ForEach(drawingOrder, id: \.self) { index in
                    let points = routes[index].coordinates.map(\.mapCoordinate)
                    if index == selectedIndex {
                        MapPolyline(coordinates: points)
                            .stroke(midnight, style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
                        MapPolyline(coordinates: points)
                            .stroke(mint, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                    } else {
                        MapPolyline(coordinates: points)
                            .stroke(Color.gray.opacity(0.85), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    }
                }
                Annotation("Origin", coordinate: origin.mapCoordinate, anchor: .center) {
                    Circle()
                        .fill(.white)
                        .frame(width: 12, height: 12)
                        .padding(5)
                        .background(mint, in: Circle())
                        .overlay { Circle().stroke(midnight, lineWidth: 2) }
                        .accessibilityLabel("Origin")
                }
                Annotation(destination.name, coordinate: destination.coordinate.mapCoordinate, anchor: .bottom) {
                    Image(systemName: "mappin.circle.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(mint, midnight)
                        .accessibilityLabel(destination.name)
                }
            }
            .mapStyle(.standard(elevation: .flat, emphasis: .muted))
            .environment(\.colorScheme, .dark)
            .simultaneousGesture(SpatialTapGesture().onEnded { value in
                if let index = closestRoute(to: value.location, proxy: proxy), index != selectedIndex {
                    onSelect(index)
                }
            })
            .overlay(alignment: .topTrailing) {
                Button(action: fitRoutes) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(midnight, in: RoundedRectangle(cornerRadius: 12))
                }
                .accessibilityLabel("Fit routes on map")
                .padding(12)
            }
            .onAppear(perform: fitRoutes)
            .onChange(of: routes) { _, _ in fitRoutes() }
            .onChange(of: origin) { _, _ in fitRoutes() }
            .onChange(of: destination) { _, _ in fitRoutes() }
        }
    }

    private func fitRoutes() {
        let coordinates = [origin, destination.coordinate] + routes.flatMap(\.coordinates)
        let points = coordinates.map { MKMapPoint($0.mapCoordinate) }
        guard let first = points.first else { return }
        var rect = MKMapRect(origin: first, size: MKMapSize(width: 0, height: 0))
        for point in points.dropFirst() {
            rect = rect.union(MKMapRect(origin: point, size: MKMapSize(width: 0, height: 0)))
        }
        let width = max(rect.width * 1.3, 1_000)
        let height = max(rect.height * 1.3, 1_000)
        position = .rect(MKMapRect(x: rect.midX - width / 2, y: rect.midY - height / 2,
                                   width: width, height: height))
    }

    private func closestRoute(to location: CGPoint, proxy: MapProxy) -> Int? {
        var best: (index: Int, distance: CGFloat)?
        for index in drawingOrder {
            let points = routes[index].coordinates.map(\.mapCoordinate)
            var previous: CGPoint?
            for coordinate in points {
                guard let point = proxy.convert(coordinate, to: .local) else {
                    previous = nil
                    continue
                }
                if let previous {
                    let distance = segmentDistance(location, previous, point)
                    if distance <= 18 && (best == nil || distance <= best!.distance) {
                        best = (index, distance)
                    }
                }
                previous = point
            }
        }
        return best?.index
    }

    private func segmentDistance(_ point: CGPoint, _ start: CGPoint, _ end: CGPoint) -> CGFloat {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(point.x - start.x, point.y - start.y) }
        let t = min(1, max(0, ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared))
        return hypot(point.x - (start.x + t * dx), point.y - (start.y + t * dy))
    }
}

private extension RouteCoordinate {
    var mapCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
