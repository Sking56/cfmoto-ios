import Foundation
import NavGeometry
import NavPlanning

// Explicit network smoke test. Never use device location or a user-selected route.
guard CommandLine.arguments.dropFirst().elementsEqual(["--public-sample"]) else { exit(2) }
do {
    let cell = RoadCell(x: -6121, y: 1889)
    let bytes = try await CensusRoadProvider().fetch(cell)
    let map = try RoadMap(geoJSON: bytes)
    let center = try RouteCoordinate(latitude: 37.79, longitude: -122.41)
    let roads = map.visible(in: RouteViewport(center: center, heading: 0, metersPerPixel: 1))
    guard !roads.isEmpty, roads.contains(where: { $0.name != nil }) else { throw PlanningError.invalidResponse }
    print("PASS · public sample · visible roads \(roads.count)")
} catch {
    print("FAIL · public street sample · \(type(of: error)) \((error as NSError).code)")
    exit(1)
}
