import Foundation
import CoreGraphics
import ImageIO
import NavPlanning
import NavManeuvers
import NavGeometry

private struct RideError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

private struct XY {
    let x: Double
    let y: Double
    init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    func toward(_ other: XY, _ fraction: Double) -> XY {
        XY(x + (other.x - x) * fraction, y + (other.y - y) * fraction)
    }
    func distance(to other: XY) -> Double { hypot(other.x - x, other.y - y) }
    func coordinate() throws -> RouteCoordinate {
        let degrees = 180 / (Double.pi * 6_371_000)
        return try RouteCoordinate(latitude: y * degrees, longitude: x * degrees)
    }
}

// A wholly synthetic route in a local plane. Quadratic corners have continuous
// tangents, and the approach follows a gentle S curve.
private func makeRoute() throws -> RouteModel {
    let corners = [XY(0, 0), XY(550, 0), XY(550, 420), XY(1150, 420),
                   XY(1500, 850), XY(2100, 850), XY(2100, 1200)]
    let instructions = ["Depart on Fern Parkway", "Turn left onto Cedar Road",
                        "Turn right onto Ridge Road", "Bear left onto Lake Highway",
                        "Bear right onto Summit Parkway", "Turn left onto Lookout Road"]
    var entry = corners, exit = corners
    for i in 1..<(corners.count - 1) {
        let incoming = corners[i].distance(to: corners[i - 1])
        let outgoing = corners[i].distance(to: corners[i + 1])
        let radius = min(65, min(incoming, outgoing) * 0.28)
        entry[i] = corners[i].toward(corners[i - 1], radius / corners[i].distance(to: corners[i - 1]))
        exit[i] = corners[i].toward(corners[i + 1], radius / corners[i].distance(to: corners[i + 1]))
    }
    var all: [RouteCoordinate] = []
    var steps: [RouteStep] = []
    var total = 0.0
    for i in 0..<(corners.count - 1) {
        var segment: [XY] = [entry[i]]
        if i == 0 {
            for j in 1...32 {
                let t = Double(j) / 32
                let p = exit[i].toward(entry[i + 1], t)
                segment.append(XY(p.x, p.y + 30 * sin(2 * .pi * t) * pow(sin(.pi * t), 2)))
            }
        } else {
            for j in 1...12 {
                let t = Double(j) / 12
                segment.append(entry[i].toward(corners[i], t).toward(corners[i].toward(exit[i], t), t))
            }
            segment.append(entry[i + 1])
        }
        let distance = zip(segment, segment.dropFirst()).reduce(0.0) { $0 + $1.0.distance(to: $1.1) }
        let coordinates = try segment.map { try $0.coordinate() }
        all.append(contentsOf: coordinates.dropLast())
        steps.append(try RouteStep(instruction: instructions[i], notice: nil,
                                   distance: distance, coordinates: coordinates))
        total += distance
    }
    let end = try corners.last!.coordinate()
    all.append(end)
    steps.append(try RouteStep(instruction: "Arrive at destination", notice: nil, distance: 0, coordinates: [end]))
    return try RouteModel(name: "Lookout Ride", coordinates: all, steps: steps,
                          totalDistance: total, expectedTravelTime: total / 15)
}

private struct Sample: Codable {
    let seconds: Double
    let status: String
    let step: Int
    let speed: Double
    let remaining: Double
    let distanceToTurn: Double
    let heading: Double
    let metersPerPixel: Double
    let gps: Bool
}

private struct Report: Codable {
    let route: String
    let samplesPerTheme: Int
    let durationSeconds: Double
    let maxSpeed: Double
    let stoppedSamples: Int
    let silentSamples: Int
    let uncertainSamples: Int
    let highwaySamples: Int
    let recovered: Bool
    let arrived: Bool
    let statuses: [String: Int]
    let timeline: [Sample]
}

private func simulate() throws -> ([GeometryFrame], Report) {
    let route = try makeRoute()
    let geometry = try RouteGeometry(route: route)
    var session = try GeometrySession(route: route)
    let start = Date(timeIntervalSince1970: 1_735_732_800)
    var position = 0.0, speed = 0.0
    var stopped = false, dwell = 0
    let stopAt = 850.0
    var frames: [GeometryFrame] = [], timeline: [Sample] = []
    var statuses: [String: Int] = [:]
    var maxSpeed = 0.0, stops = 0, silent = 0
    var recovered = false, arrived = false
    var uncertain = 0, highway = 0
    var visited: Set<Int> = []
    var firstTurnSeen = false
    var lastFixSecond: Int?
    for second in 0..<240 {
        let time = start.addingTimeInterval(Double(second))
        if second > 0 && !arrived {
            let cruise = position < 650 ? 10.0 : position < 1350 ? 15.0 : 30.0
            let limit = sqrt(max(0, 2 * 3 * (geometry.length - position)))
            let stopLimit = stopped ? Double.infinity : sqrt(max(0, 2 * 3 * (stopAt - position)))
            let target = min(cruise, min(limit, stopLimit))
            speed = max(0, min(speed + 3, max(speed - 3, target)))
            if dwell > 0 {
                speed = 0
                dwell -= 1
                if dwell == 0 { stopped = true }
            } else if !stopped && position + speed >= stopAt {
                position = stopAt
                speed = 0
                dwell = 7
            } else {
                position = min(geometry.length, position + speed)
            }
        }
        // Lose GPS before the first turn. Recovery occurs while moving,
        // well before the later stop at 850 m.
        let gps = !(25...43).contains(second)
        if gps {
            let fix = RideFix(coordinate: geometry.coordinate(at: position), timestamp: time,
                              accuracy: 4, speed: speed)
            session.receive(fix, course: speed >= 2 ? geometry.bearing(at: position) : nil, now: time)
            lastFixSecond = second
        } else { silent += 1 }
        let frame = session.frame(at: time)
        let progress = frame.card.progress
        let status = String(describing: progress.status)
        guard progress.status != .offRoute, progress.status != .wrongWay else {
            throw RideError("Unexpected route status at second \(second): \(status)")
        }
        if progress.status == .uncertain {
            guard !gps, let lastFixSecond, second - lastFixSecond > 10 else {
                throw RideError("Unexpected uncertainty at second \(second)")
            }
            uncertain += 1
        }
        if second == 44 {
            guard progress.status == .tracking, speed >= 2, !stopped else {
                throw RideError("GPS did not recover while moving before the stop")
            }
            recovered = true
        }
        if progress.status == .tracking {
            visited.insert(progress.stepIndex)
            if progress.stepIndex == 1 && frame.card.maneuver.kind == .left &&
                progress.distanceToTurn < 50 {
                firstTurnSeen = true
            }
            if speed >= 25 { highway += 1 }
        }
        statuses[status, default: 0] += 1
        maxSpeed = max(maxSpeed, speed)
        if speed < 0.5 && stopped == false && position == stopAt && progress.status == .tracking { stops += 1 }
        timeline.append(Sample(seconds: Double(second), status: status, step: frame.card.progress.stepIndex,
                               speed: speed, remaining: progress.remaining,
                               distanceToTurn: progress.distanceToTurn, heading: frame.heading, metersPerPixel: frame.metersPerPixel, gps: gps))
        frames.append(frame)
        if frame.card.progress.status == .arrived {
            arrived = true
            break
        }
    }
    guard arrived, recovered, silent == 19, uncertain > 0, stops >= 5, highway >= 5,
          firstTurnSeen, Set(1...5).isSubset(of: visited), (150...240).contains(frames.count) else {
        throw RideError("Simulation did not cover the required ride events")
    }
    let report = Report(route: route.name, samplesPerTheme: frames.count,
                        durationSeconds: timeline.last!.seconds, maxSpeed: maxSpeed,
                        stoppedSamples: stops, silentSamples: silent, uncertainSamples: uncertain,
                        highwaySamples: highway, recovered: recovered,
                        arrived: arrived, statuses: statuses, timeline: timeline)
    return (frames, report)
}

private func writePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
        throw RideError("Cannot create PNG")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw RideError("Cannot finish PNG") }
}

private func writePlayback(_ samples: [Sample], output: URL) throws {
    let json = String(decoding: try JSONEncoder().encode(samples), as: UTF8.self)
    let html = #"""
    <!doctype html>
    <html lang="en"><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Lookout Ride</title>
    <style>
    *{box-sizing:border-box}body{margin:0;background:#081820;color:#e7f4f2;font:16px system-ui,sans-serif}
    main{width:min(1000px,100%);margin:auto;padding:clamp(16px,4vw,48px)}
    .eyebrow{letter-spacing:.18em;font-size:12px;color:#69dbc2;font-weight:700}
    h1{font-size:clamp(30px,5vw,52px);letter-spacing:-.05em;margin:6px 0}
    p{color:#9dbbbd;margin:0 0 24px}.panel{background:#102932;border:1px solid #25444c;border-radius:20px;padding:clamp(12px,2vw,22px)}
    img{display:block;width:100%;aspect-ratio:2;object-fit:contain;background:#081820;border-radius:12px}
    input{width:100%;accent-color:#67dfc2;margin:18px 0 12px}
    .controls{display:flex;flex-direction:column;gap:12px}
    .control-row,.control-group{display:flex;gap:10px;align-items:center;flex-wrap:wrap}
    .control-row{justify-content:space-between}
    .control-group{min-width:0}
    .control-group select,.control-group button{flex:0 0 auto}
    @media(max-width:560px){.control-row{justify-content:flex-start}.control-group{gap:8px}}
    button,select{font:inherit;border:1px solid #37616a;border-radius:10px;padding:9px 14px;background:#173b45;color:#e7f4f2;cursor:pointer}
    button{background:#67dfc2;color:#082820;font-weight:700;min-width:86px}
    #label{color:#b0cecf;font-variant-numeric:tabular-nums}
    </style></head><body><main>
    <div class="eyebrow">SYNTHETIC NAVIGATION · OFFLINE</div><h1>Lookout Ride</h1>
    <p>Explore curves, intersections, a stop and GPS recovery.</p>
    <section class="panel"><img id="frame" alt="Navigation simulation frame" src="day-imperial/000.png">
    <input id="scrub" type="range" min="0" value="0" aria-label="Timeline">
    <div class="controls">
      <div class="control-row">
        <div class="control-group"><button id="play">Play</button><button id="replay">Replay</button>
          <select id="rate" aria-label="Playback speed"><option value="1">1×</option><option value="4">4×</option><option value="10">10×</option></select>
        </div>
        <span id="label" aria-live="off"></span>
      </div>
      <div class="control-row">
        <div class="control-group"><button id="turn">First turn</button><button id="gap">GPS gap</button><button id="recovery">Recovery</button></div>
        <div class="control-group">
          <select id="units" aria-label="Units"><option value="imperial">US / mph</option><option value="metric">Metric</option></select>
          <select id="theme" aria-label="Theme"><option value="day">Day</option><option value="night">Night</option></select>
        </div>
      </div>
    </div></section></main><script>
    const frames=__FRAMES__;
    const el=id=>document.getElementById(id);
    const image=el('frame'), scrub=el('scrub'), play=el('play'), rate=el('rate'), theme=el('theme'), units=el('units');
    let index=0, playing=false, clock=0, previous=0, request=0;
    scrub.max=frames.length-1;
    function show(i){
      index=i; scrub.value=i; const f=frames[i];
      image.src=theme.value+(units.value==='imperial'?'-imperial':'')+'/'+String(i).padStart(3,'0')+'.png';
      const speed=f.gps && f.status!=='arrived'
        ? ' · '+(units.value==='imperial'?Math.round(f.speed*2.236936)+' mph':Math.round(f.speed*3.6)+' km/h') : '';
      el('label').textContent=Math.floor(f.seconds)+'s · '+f.status+speed+(f.gps?'':' · GPS silent');
    }
    function pause(){playing=false;cancelAnimationFrame(request);play.textContent='Play';}
    function tick(now){
      if(!playing)return;
      if(previous)clock+=(now-previous)*Number(rate.value)/1000;
      previous=now;
      while(index+1<frames.length && frames[index+1].seconds<=clock)show(index+1);
      if(index===frames.length-1){pause();return;}
      request=requestAnimationFrame(tick);
    }
    function start(){if(index===frames.length-1)show(0);clock=frames[index].seconds;
      previous=0;playing=true;play.textContent='Pause';request=requestAnimationFrame(tick);}
    play.onclick=()=>playing?pause():start();
    el('replay').onclick=()=>{pause();show(0);start();};
    scrub.oninput=()=>{show(Number(scrub.value));clock=frames[index].seconds;previous=0;
      if(index===frames.length-1)pause();};
    function jump(i){if(i<0)return;pause();show(i);clock=frames[i].seconds;previous=0;}
    el('turn').onclick=()=>jump(frames.findIndex(f=>f.status==='tracking' && f.step===1 && f.distanceToTurn<50));
    el('gap').onclick=()=>jump(frames.findIndex(f=>!f.gps));
    el('recovery').onclick=()=>jump(frames.findIndex((f,i)=>i>0 && f.gps && !frames[i-1].gps));
    theme.onchange=units.onchange=()=>show(index);
    show(0);
    </script></body></html>
    """#
    try html.replacingOccurrences(of: "__FRAMES__", with: json)
        .write(to: output.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
}

private func run() throws {
    guard CommandLine.arguments.count == 2 else { throw RideError("Usage: Nav3Ride <output-directory>") }
    let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let (frames, report) = try simulate()
    let renderer = GeometryRenderer()
    for (theme, name) in [(CardTheme.daylight, "day"), (.dark, "night")] {
        for (units, suffix) in [(RideUnits.metric, ""), (.imperial, "-imperial")] {
            let directory = output.appendingPathComponent(name + suffix, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for (index, frame) in frames.enumerated() {
                try autoreleasepool {
                    let image = try renderer.render(frame, theme: theme, units: units)
                    try writePNG(image, to: directory.appendingPathComponent(String(format: "%03d.png", index)))
                }
            }
        }
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(report).write(to: output.appendingPathComponent("telemetry.json"), options: .atomic)
    try writePlayback(report.timeline, output: output)
    print("Wrote Lookout Ride playback")
}

do {
    try run()
} catch {
    FileHandle.standardError.write(Data("Nav3Ride: \(error)\n".utf8))
    exit(1)
}
