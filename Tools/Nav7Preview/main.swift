import Foundation
import AppKit
import NavGeometry
import NavManeuvers
import NavPlanning

// Use the identical offline sample as the iOS probe, with no live route or fix.
func run() throws {
    let directory = URL(fileURLWithPath: "build/Nav7", isDirectory: true)
    let map = try RoadMap(geoJSON: Data(contentsOf: directory.appendingPathComponent("sample.geojson")))
    let center = try RouteCoordinate(latitude: 37.779398571318765, longitude: -122.398681640625)
    let renderer = GeometryRenderer()
    let card = DashboardCard(maneuver: Maneuver(kind: .straight, road: "Offline sample", instruction: "Preview"),
                             progress: RideProgress(status: .tracking, stepIndex: 0, distanceToTurn: 400,
                                                    remaining: 800, secondsRemaining: 120, speed: 0),
                             arrival: Date(timeIntervalSince1970: 1_700_000_000))
    var durations = [Double]()
    var minimum = Int.max
    for step in 0..<36 {
        let start = ProcessInfo.processInfo.systemUptime
        let view = RouteViewport(center: center, heading: Double(step * 10), metersPerPixel: 1)
        let roads = map.visible(in: view)
        guard !roads.isEmpty else { throw PlanningError.invalidResponse }
        minimum = min(minimum, roads.count)
        let frame = GeometryFrame(card: card, history: [], ahead: [], metersPerPixel: 1,
                                  heading: view.heading, turn: nil, roads: roads)
        let image = try renderer.render(frame, theme: .dark, units: .imperial)
        guard image.width == 800, image.height == 400 else { throw PlanningError.invalidResponse }
        durations.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
        if step == 0 {
            let bitmap = NSBitmapImageRep(cgImage: image)
            guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw PlanningError.unavailable }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            let credit: NSString = "OpenFreeMap © OpenMapTiles · Data from OpenStreetMap"
            credit.draw(at: NSPoint(x: 6, y: 60), withAttributes: [
                .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.white,
                .backgroundColor: NSColor.black
            ])
            NSGraphicsContext.restoreGraphicsState()
            guard let bytes = bitmap.representation(using: .png, properties: [:]) else { throw PlanningError.unavailable }
            try bytes.write(to: directory.appendingPathComponent("preview.png"), options: .atomic)
        }
    }
    print("PASS · 36 headings · 800 × 400 · minimum visible road runs \(minimum) · median \(Int(durations.sorted()[18])) ms")
}

do { try run() } catch {
    print("Could not render sample (\(error)). Prepare the NAV-7 tile and GeoJSON first.")
    exit(1)
}
