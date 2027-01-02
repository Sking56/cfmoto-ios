import Foundation
import AppKit
import NavGeometry
import NavManeuvers
import NavPlanning

// Use the identical offline sample as the iOS probe, with no live route or fix.
func run() async throws {
    let directory = URL(fileURLWithPath: "build/Nav7", isDirectory: true)
    let guidance = CommandLine.arguments.contains("--guidance")
    let freeDrive = CommandLine.arguments.contains("--freedrive")
    let native = freeDrive || guidance || CommandLine.arguments.contains("--native") || CommandLine.arguments.contains("--fetch-public-sample")
    let map: RoadMap
    if native {
        let tile = VectorTile(x: 2621, y: 6332)
        let data: Data
        if CommandLine.arguments.contains("--fetch-public-sample") {
            data = try await OpenFreeMapProvider().fetch(tile)
        } else {
            data = try Data(contentsOf: directory.appendingPathComponent("sample.pbf"))
        }
        let json = try VectorDecoder.geoJSON(data, tile: tile)
        print("Decoded \(data.count) bytes to \(json.count) bytes")
        map = try RoadMap(vectorGeoJSON: json)
    } else {
        map = try RoadMap(geoJSON: Data(contentsOf: directory.appendingPathComponent("sample.geojson")))
    }
    let center = try RouteCoordinate(latitude: 37.779398571318765, longitude: -122.398681640625)
    let renderer = GeometryRenderer()
    let day = CommandLine.arguments.contains("--day")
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
        let areas = map.areas(in: view)
        if native && step == 0 {
            print("Visible area counts", Dictionary(grouping: areas, by: { $0.kind.rawValue }).mapValues { $0.count })
        }
        guard !roads.isEmpty else { throw PlanningError.invalidResponse }
        minimum = min(minimum, roads.count)
        let frame = GeometryFrame(card: card, history: [], ahead: [], metersPerPixel: 1,
                                  heading: view.heading, turn: nil, roads: roads, areas: areas, vectorAttribution: map.vectorAttribution)
        let output: GeometryFrame
        if freeDrive {
            var session = FreeDriveSession(roadMap: map)
            let now = Date(timeIntervalSince1970: 1_700_000_000)
            session.receive(RideFix(coordinate: center, timestamp: now, accuracy: 3, speed: 13),
                            course: view.heading, now: now)
            output = session.frame(at: now)
        } else if guidance {
            // Synthetic consecutive turns are screen-space examples only.
            let sample = DashboardCard(
                maneuver: Maneuver(kind: .right, road: "Harrison Street", instruction: "Turn right"),
                progress: RideProgress(status: .tracking, stepIndex: 1, distanceToTurn: 95,
                                       remaining: 13600, secondsRemaining: 1200, speed: 13),
                arrival: card.arrival)
            output = GeometryFrame(card: sample, history: [CGPoint(x: 400, y: 359), CGPoint(x: 400, y: 259)],
                                   ahead: [CGPoint(x: 400, y: 259), CGPoint(x: 400, y: 164),
                                           CGPoint(x: 468, y: 164), CGPoint(x: 468, y: 69)],
                                   metersPerPixel: 1, heading: view.heading, turn: CGPoint(x: 400, y: 164),
                                   roads: roads, areas: areas, vectorAttribution: true,
                                   followingManeuver: Maneuver(kind: .left, road: nil, instruction: "Turn left"),
                                   followingDistance: 68)
        } else {
            output = frame
        }
        let image = try renderer.render(output, theme: day ? .daylight : .dark, units: .imperial)
        guard image.width == 800, image.height == 400 else { throw PlanningError.invalidResponse }
        durations.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
        if step == 0 {
            let bitmap = NSBitmapImageRep(cgImage: image)
            if !native {
                guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw PlanningError.unavailable }
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = context
                let credit: NSString = "OpenFreeMap © OpenMapTiles · Data from OpenStreetMap"
                credit.draw(at: NSPoint(x: 6, y: 60), withAttributes: [
                    .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.white,
                    .backgroundColor: NSColor.black
                ])
                NSGraphicsContext.restoreGraphicsState()
            }
            guard let bytes = bitmap.representation(using: .png, properties: [:]) else { throw PlanningError.unavailable }
            let name = freeDrive ? (day ? "freedrive-day.png" : "freedrive.png") : guidance ? (day ? "guidance-day.png" : "guidance.png")
                                : (day ? "day.png" : (native ? "native.png" : "preview.png"))
            try bytes.write(to: directory.appendingPathComponent(name), options: .atomic)
        }
    }
    print("PASS · 36 headings · 800 × 400 · minimum visible road runs \(minimum) · median \(Int(durations.sorted()[18])) ms")
}

do { try await run() } catch {
    print("Could not render sample (\(error)). Prepare the NAV-7 tile and GeoJSON first.")
    exit(1)
}
