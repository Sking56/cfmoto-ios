import Foundation
import CoreGraphics
import ImageIO
import CoreVideo
import NavPlanning
import NavManeuvers
import NavGeometry
import NavProjection

let directory = URL(fileURLWithPath: "build/Nav6Preview", isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let data = try Fixture.geoJSON()
try data.write(to: directory.appendingPathComponent("Harbor.geojson"))
let map = try RoadMap(geoJSON: data)
let route = try Fixture.route()
let shape = try RouteGeometry(route: route)
let renderer = ProjectionRenderer()
var session = try GeometrySession(route: route, roadMap: map)
let start = Date(timeIntervalSince1970: 1_700_000_000)
var samples: [Double] = []
for i in 0...85 {
    let instant = ProcessInfo.processInfo.systemUptime
    let distance = Double(i) * 10
    let now = start.addingTimeInterval(Double(i))
    session.receive(RideFix(coordinate: shape.coordinate(at: distance), timestamp: now,
                            accuracy: 4, speed: 10), course: shape.bearing(at: distance), now: now)
    let frame = session.frame(at: now)
    guard frame.card.progress.status == .tracking, !frame.roads.isEmpty else { throw PlanningError.invalidResponse }
    for (name, theme) in [("night", CardTheme.dark), ("day", CardTheme.daylight)] {
        let rendered = try renderer.renderWithPreview(frame, counter: UInt32(i + 1), fullArtwork: true, theme: theme)
        guard CVPixelBufferGetWidth(rendered.buffer) == 800, CVPixelBufferGetHeight(rendered.buffer) == 400
        else { throw PlanningError.invalidResponse }
        if [6, 18, 28, 45, 55, 67, 77].contains(i) {
            let url = directory.appendingPathComponent("\(name)-\(i).png")
            guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
                throw PlanningError.unavailable
            }
            CGImageDestinationAddImage(dest, rendered.image, nil)
            guard CGImageDestinationFinalize(dest) else { throw PlanningError.unavailable }
        }
    }
    samples.append((ProcessInfo.processInfo.systemUptime - instant) * 1000)
}
print("PASS · \(samples.count * 2) dashboard frames · 800 × 400 · median day/night pair \(Int(samples.sorted()[samples.count/2])) ms")
