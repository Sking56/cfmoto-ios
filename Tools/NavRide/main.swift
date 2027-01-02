import Foundation
import CoreGraphics
import ImageIO
import NavPlanning
import NavManeuvers

struct RideError: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

struct Frame: Codable {
    let sample: Int
    let status: String
    let step: Int
    let distanceToTurn: Double
    let remaining: Double
}

struct Report: Codable {
    let route: String
    let samples: Int
    let visitedSteps: [Int]
    let statuses: [String: Int]
    let failureChecks: [String: String]
    let timeline: [Frame]
}

func makeRoute() throws -> RouteModel {
    // Local synthetic coordinates near the equator, in meters.
    let xy: [(Double, Double)] = [
        (0, 0), (240, 0), (240, 220), (480, 220),
        (480, 440), (700, 440), (700, 660), (920, 660)
    ]
    let points = try xy.map { x, y in
        try RouteCoordinate(latitude: y / 111194.9266, longitude: x / 111194.9266)
    }
    let instructions = [
        "Depart on Harbor Road", "Turn left onto Cedar Avenue",
        "Turn right onto Ridge Road", "Take the left exit onto Lake Road",
        "Enter the roundabout and take the second exit onto Park Road",
        "Turn left onto Meadow Lane", "Turn right onto Summit Road"
    ]
    var steps: [RouteStep] = []
    var geometry: [RouteCoordinate] = []
    var total = 0.0
    for i in instructions.indices {
        var segment = [points[i], points[i + 1]]
        if i == 4 {
            let arc = try [(530.0, 490.0), (590, 510), (650, 490)].map { x, y in
                try RouteCoordinate(latitude: y / 111194.9266, longitude: x / 111194.9266)
            }
            segment = [points[i]] + arc + [points[i + 1]]
        }
        let distance = zip(segment, segment.dropFirst()).reduce(0.0) { sum, pair in
            sum + hypot((pair.1.longitude - pair.0.longitude) * 111194.9266,
                        (pair.1.latitude - pair.0.latitude) * 111194.9266)
        }
        total += distance
        geometry += segment.dropLast()
        steps.append(try RouteStep(instruction: instructions[i], notice: nil,
                                   distance: distance, coordinates: segment))
    }
    geometry.append(points.last!)
    steps.append(try RouteStep(instruction: "Arrive at destination", notice: nil,
                               distance: 0, coordinates: [points.last!]))
    return try RouteModel(name: "Summit Loop Preview", coordinates: geometry, steps: steps,
                          totalDistance: total, expectedTravelTime: total / 10)
}

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
        throw RideError("Cannot create PNG: \(url.path)")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw RideError("Cannot finish PNG: \(url.path)") }
}

struct PlaybackFrame: Codable {
    let step: Int
    let status: String
    let seconds: Double
}

func writePlayback(cards: [(DashboardCard, Date)], start: Date, output: URL) throws {
    guard !cards.isEmpty else { throw RideError("No playback samples") }
    let directory = output.appendingPathComponent("frames", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let renderer = ManeuverRenderer()
    var metadata: [PlaybackFrame] = []
    for (index, sample) in cards.enumerated() {
        try autoreleasepool {
            let image = try renderer.render(sample.0, theme: .dark, units: .imperial)
            try writePNG(image, to: directory.appendingPathComponent(String(format: "%03d.png", index)))
        }
        metadata.append(PlaybackFrame(step: sample.0.progress.stepIndex,
                                      status: String(describing: sample.0.progress.status),
                                      seconds: sample.1.timeIntervalSince(start)))
    }
    let data = try JSONEncoder().encode(metadata)
    guard let json = String(data: data, encoding: .utf8) else { throw RideError("Cannot encode playback") }
    let html = #"""
    <!doctype html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Summit Ride Playback</title>
    <style>
    * { box-sizing: border-box }
    body { margin:0; background:#071b20; color:#d9f6ef; font:16px system-ui,sans-serif; min-height:100vh; display:grid; place-items:center }
    main { width:min(900px,100%); padding:clamp(16px,4vw,42px) }
    h1 { font-size:clamp(24px,5vw,40px); margin:0 0 6px; letter-spacing:-.04em }
    .sub { color:#86b8b0; margin:0 0 24px }
    .panel { background:#102b30; border:1px solid #255158; border-radius:20px; padding:clamp(12px,3vw,24px); box-shadow:0 16px 48px #0005 }
    img { display:block; width:100%; aspect-ratio:2; object-fit:contain; border-radius:12px; background:#071b20 }
    .controls { display:flex; gap:12px; align-items:center; flex-wrap:wrap; margin-top:18px }
    button, select { background:#17434a; color:#e4fff7; border:1px solid #397078; border-radius:10px; padding:10px 16px; font:inherit; cursor:pointer }
    button { background:#53d5ba; color:#08231f; font-weight:650; min-width:90px }
    input[type=range] { width:100%; accent-color:#53d5ba; margin:16px 0 0; cursor:pointer }
    #label { flex:1; color:#a9d4cc; font-variant-numeric:tabular-nums }
    </style>
    </head>
    <body><main>
    <h1>Summit ride</h1><p class="sub">Offline dashboard playback · Dark / Imperial</p>
    <section class="panel">
    <img id="frame" src="frames/000.png" alt="Dashboard playback frame">
    <input id="scrub" type="range" min="0" value="0" aria-label="Playback position">
    <div class="controls">
    <button id="toggle" type="button">Play</button>
    <span id="label"></span>
    <select id="rate" aria-label="Playback rate"><option value="1">1x</option><option value="4">4x</option><option value="10">10x</option></select>
    </div>
    </section>
    </main>
    <script>
    const frames = __FRAMES__;
    const image = document.getElementById('frame'), scrub = document.getElementById('scrub');
    const toggle = document.getElementById('toggle'), rate = document.getElementById('rate');
    const label = document.getElementById('label');
    const last = frames.length - 1;
    scrub.max = last;
    let index = 0, playing = false, clock = 0, previous = 0, request = 0;
    function show(i) {
      index = i;
      image.src = 'frames/' + String(i).padStart(3,'0') + '.png';
      scrub.value = i;
      const f = frames[i];
      label.textContent = 'Step ' + f.step + ' · ' + f.status + ' · ' + Math.floor(f.seconds) + 's';
    }
    function pause() { cancelAnimationFrame(request); playing = false; toggle.textContent = 'Play'; }
    function tick(now) {
      if (!playing) return;
      if (previous) clock += (now - previous) * Number(rate.value) / 1000;
      previous = now;
      while (index < last && frames[index + 1].seconds <= clock) show(index + 1);
      if (index === last) { pause(); return; }
      request = requestAnimationFrame(tick);
    }
    toggle.addEventListener('click', () => {
      if (playing) { pause(); return; }
      if (index === last) show(0);
      clock = frames[index].seconds; previous = 0;
      playing = true; toggle.textContent = 'Pause'; request = requestAnimationFrame(tick);
    });
    scrub.addEventListener('input', () => {
      show(Number(scrub.value)); clock = frames[index].seconds; previous = 0;
      if (index === last) pause();
    });
    show(0);
    </script>
    </body></html>
    """#
    try html.replacingOccurrences(of: "__FRAMES__", with: json)
        .write(to: output.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
}

func run() throws {
    guard CommandLine.arguments.count == 2 else { throw RideError("Usage: NavRide <output-directory>") }
    let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let route = try makeRoute()
    let start = Date(timeIntervalSince1970: 1_735_732_800)
    let samples = try RouteSimulation(speed: 10, interval: 1, stationarySamples: 3)
        .samples(for: route, startingAt: start)
    // Hold position for five seconds midway through the ride.
    var ride: [(coordinate: RouteCoordinate, timestamp: Date, speed: Double)] = []
    for (i, sample) in samples.enumerated() {
        let stop = samples.count / 2
        let delay = i > stop ? 5.0 : 0.0
        ride.append((sample.coordinate, sample.timestamp.addingTimeInterval(delay), i < 4 ? 0 : 10))
        if i == stop {
            for second in 1...5 {
                ride.append((sample.coordinate, sample.timestamp.addingTimeInterval(Double(second)), 0))
            }
        }
    }
    var tracker = try RideTracker(route: route)
    var frames: [Frame] = []
    var visited: [Int] = []
    var statuses: [String: Int] = [:]
    var previews: [Int: DashboardCard] = [:]
    var playback: [(DashboardCard, Date)] = []
    let expectedKinds: [TurnKind] = [.left, .right, .exitLeft, .roundabout, .left, .right, .arrive]
    var previousIndex = -1
    var lastProgress: RideProgress?
    for (i, sample) in ride.enumerated() {
        let fix = RideFix(coordinate: sample.coordinate, timestamp: sample.timestamp,
                          accuracy: 4, speed: sample.speed)
        let progress = tracker.update(fix)
        if progress.stepIndex < previousIndex { throw RideError("Step index regressed at sample \(i)") }
        if progress.stepIndex != previousIndex {
            visited.append(progress.stepIndex)
            previousIndex = progress.stepIndex
        }
        let card = dashboardCard(route: route, progress: progress, now: sample.timestamp)
        if progress.status == .tracking {
            guard (1...7).contains(progress.stepIndex),
                  card.maneuver.kind == expectedKinds[progress.stepIndex - 1] else {
                throw RideError("Unexpected dashboard maneuver at step \(progress.stepIndex)")
            }
        } else if progress.status == .arrived && card.maneuver.kind != .arrive {
            throw RideError("Expected arrival dashboard")
        }
        playback.append((card, sample.timestamp))
        let status = String(describing: progress.status)
        statuses[status, default: 0] += 1
        frames.append(Frame(sample: i, status: status, step: progress.stepIndex,
                            distanceToTurn: progress.distanceToTurn, remaining: progress.remaining))
        if previews[progress.stepIndex] == nil && progress.status == .tracking {
            previews[progress.stepIndex] = dashboardCard(route: route, progress: progress, now: sample.timestamp)
        }
        lastProgress = progress
    }
    guard let final = lastProgress, final.status == .arrived else {
        throw RideError("Expected arrival at route end")
    }
    guard visited == Array(1...7) else {
        throw RideError("Tracker failed to advance through route steps: \(visited)")
    }
    var checks: [String: String] = [:]
    func fix(_ coordinate: RouteCoordinate, _ seconds: Double, _ accuracy: Double, _ speed: Double?) -> RideFix {
        RideFix(coordinate: coordinate, timestamp: start.addingTimeInterval(seconds),
                accuracy: accuracy, speed: speed)
    }
    var off = try RideTracker(route: route)
    _ = off.update(fix(route.coordinates[0], 0, 4, 10))
    let remote = try RouteCoordinate(latitude: 0.01, longitude: 0)
    var offResult = off.update(fix(remote, 5, 4, 10))
    for t in 6...10 { offResult = off.update(fix(remote, Double(t), 4, 10)) }
    guard offResult.status == .offRoute else { throw RideError("Expected offRoute, got \(offResult.status)") }
    checks["offRoute"] = String(describing: offResult.status)
    var poor = try RideTracker(route: route)
    let poorResult = poor.update(fix(route.coordinates[0], 0, 1000, nil))
    guard poorResult.status == .uncertain else { throw RideError("Expected uncertain for poor accuracy, got \(poorResult.status)") }
    checks["poorAccuracy"] = String(describing: poorResult.status)
    var reverse = try RideTracker(route: route)
    let reversePoints = try [180.0, 160, 130, 100, 70, 40].map {
        try RouteCoordinate(latitude: 0, longitude: $0 / 111194.9266)
    }
    var reverseResult = reverse.update(fix(reversePoints[0], 0, 4, 10))
    for i in 1..<reversePoints.count {
        reverseResult = reverse.update(fix(reversePoints[i], Double(i * 3), 4, 10))
    }
    guard reverseResult.status == .wrongWay else { throw RideError("Expected wrongWay, got \(reverseResult.status)") }
    checks["reverse"] = String(describing: reverseResult.status)
    checks["arrival"] = String(describing: final.status)
    let arrivalCard = dashboardCard(route: route, progress: final, now: ride.last!.timestamp)
    let renderer = ManeuverRenderer()
    var session = try RideSession(route: route)
    session.receive(fix(route.coordinates[0], 0, 4, 10), now: start)
    let silent = session.card(at: start.addingTimeInterval(19))
    guard silent.progress.status == .uncertain else { throw RideError("Expected uncertain after GPS silence") }
    checks["gpsSilence19s"] = String(describing: silent.progress.status)
    let warnings = [
        ("off-route", dashboardCard(route: route, progress: offResult, now: start.addingTimeInterval(10))),
        ("wrong-way", dashboardCard(route: route, progress: reverseResult, now: start.addingTimeInterval(12))),
        ("uncertain", silent)
    ]
    for (name, card) in warnings {
        let image = try renderer.render(card, theme: .dark, units: .metric)
        try writePNG(image, to: output.appendingPathComponent("summit-warning-\(name).png"))
    }
    for index in previews.keys.sorted() {
        guard let card = previews[index] else { continue }
        for (theme, themeName) in [(CardTheme.dark, "dark"), (.daylight, "daylight")] {
            for (units, unitName) in [(RideUnits.metric, "metric"), (.imperial, "imperial")] {
                let image = try renderer.render(card, theme: theme, units: units)
                let name = String(format: "summit-step-%02d-%@-%@.png", index, themeName, unitName)
                try writePNG(image, to: output.appendingPathComponent(name))
            }
        }
    }
    for (theme, themeName) in [(CardTheme.dark, "dark"), (.daylight, "daylight")] {
        for (units, unitName) in [(RideUnits.metric, "metric"), (.imperial, "imperial")] {
            let image = try renderer.render(arrivalCard, theme: theme, units: units)
            try writePNG(image, to: output.appendingPathComponent("summit-arrival-\(themeName)-\(unitName).png"))
        }
    }
    try writePlayback(cards: playback, start: start, output: output)
    let report = Report(route: route.name, samples: ride.count, visitedSteps: visited,
                        statuses: statuses, failureChecks: checks, timeline: frames)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(report).write(to: output.appendingPathComponent("summit-ride-report.json"), options: .atomic)
    print("Wrote ride artifacts to \(output.path)")
}

do {
    try run()
} catch {
    FileHandle.standardError.write(Data("NavRide: \(error)\n".utf8))
    exit(1)
}
