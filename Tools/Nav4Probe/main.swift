import Foundation
import Network
import os
import NavPlanning
import NavGeometry
import NavManeuvers
@_spi(Testing) import NavProjection

// A forward-only zigzag near the equator. Its length exceeds the longest
// requested ride, and successive legs alternate left and right.
private func makeRoute() throws -> RouteModel {
    let radius = 6_371_000.0
    let degrees = 180 / Double.pi
    var coordinates = [try RouteCoordinate(latitude: 0, longitude: 0)]
    var steps: [RouteStep] = []
    var x = 0.0
    var y = 0.0
    var offset = 0.0
    for index in 0..<200 {
        let dx = index == 0 ? 35.0 : 85.0
        let dy = index == 0 ? 0.0 : (index % 2 == 1 ? 85.0 : -85.0)
        x += dx
        y += dy
        let end = try RouteCoordinate(latitude: y / radius * degrees,
                                      longitude: x / radius * degrees)
        let start = coordinates[coordinates.count - 1]
        let length = hypot(dx, dy)
        let instruction = index == 0 ? "Depart" :
            (index % 2 == 1 ? "Turn left onto Ridge Road" : "Turn right onto Valley Road")
        steps.append(try RouteStep(instruction: instruction, notice: nil,
                                   distance: length, coordinates: [start, end]))
        coordinates.append(end)
        offset += length
    }
    steps.append(try RouteStep(instruction: "Arrive at destination", notice: nil,
                               distance: 0, coordinates: [coordinates[coordinates.count - 1]]))
    return try RouteModel(name: "NAV-4E loopback", coordinates: coordinates, steps: steps,
                           totalDistance: offset, expectedTravelTime: offset / 10)
}

private struct Observations {
    var tracking = false
    var uncertain = false
    var recovered = false
    var advanced = false
    var firstRemaining: Double?
    var firstStep: Int?
    var turn = false
}

private func attempt(route: RouteModel, geometry: RouteGeometry, service: NWEndpoint,
                     deadline: Date, ports: [UInt16], scenario: String) throws
    -> (RideEnd, RideStats, Observations, TimeInterval)? {
    let done = DispatchSemaphore(value: 0)
    let final = OSAllocatedUnfairLock(initialState: Optional<(RideEnd, RideStats)>.none)
    let observations = OSAllocatedUnfairLock(initialState: Observations())
    let stream = try RideStream(
        route: route, dashboardService: service, deadline: deadline,
        theme: scenario == "day" ? .daylight : .dark,
        update: { stats in
            guard let card = stats.card else { return }
            observations.withLock { state in
                let progress = card.progress
                if progress.status == .uncertain && state.tracking {
                    state.uncertain = true
                }
                if progress.status == .tracking {
                    state.tracking = true
                    if state.uncertain { state.recovered = true }
                    if state.firstRemaining == nil {
                        state.firstRemaining = progress.remaining
                        state.firstStep = progress.stepIndex
                    }
                    if let first = state.firstRemaining, let step = state.firstStep,
                       first - progress.remaining > 5, progress.stepIndex > step {
                        state.advanced = true
                    }
                    if card.maneuver.kind == .left || card.maneuver.kind == .right {
                        state.turn = true
                    }
                }
            }
        },
        completed: { reason, stats in
            final.withLock { $0 = (reason, stats) }
            done.signal()
        })
    stream.startLoopback(ports: ports)
    let start = DispatchTime.now()
    var sample = 0
    while Date() < deadline {
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9
        let distance = elapsed * 10
        if !(scenario == "gps" && elapsed >= 3 && elapsed < 17) {
            let coordinate = geometry.coordinate(at: distance)
            stream.receive(RideFix(coordinate: coordinate, timestamp: Date(), accuracy: 3, speed: 10),
                           course: geometry.bearing(at: distance))
        }
        sample = max(sample + 1, Int(elapsed * 10) + 1)
        if done.wait(timeout: start + .milliseconds(sample * 100)) == .success { break }
    }
    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9
    if final.withLock({ $0 == nil }) {
        stream.stop(.timeLimit)
        guard done.wait(timeout: .now() + .seconds(10)) == .success else { return nil }
    }
    guard let (reason, stats) = final.withLock({ $0 }) else { return nil }
    return (reason, stats, observations.withLock { $0 }, elapsed)
}

private func run(_ args: [String]) throws -> Int32 {
    guard args.count == 6, ["live", "day", "gps", "disconnect", "stall", "retry"].contains(args[0]),
          let seconds = Int(args[1]), (5...1800).contains(seconds) else { return 1 }
    let ports = args.dropFirst(2).compactMap { UInt16($0) }
    guard ports.count == 4, ports.allSatisfy({ $0 > 0 }) else { return 1 }
    let scenario = args[0]
    let route = try makeRoute()
    let geometry = try RouteGeometry(route: route)
    let service = NWEndpoint.service(name: "NAV-4E", type: "_easyconn._tcp",
                                     domain: "local.", interface: nil)
    let deadline = Date().addingTimeInterval(TimeInterval(seconds + 20))
    if scenario == "retry" {
        var recovery = DashboardRecovery(service: service, deadline: deadline, enabled: true)
        guard let (reason, stats, _, _) = try attempt(route: route, geometry: geometry,
                service: service, deadline: deadline, ports: ports, scenario: scenario),
              reason == .receiverClosed, !stats.streaming, stats.sent > 0,
              recovery.request(reason, sent: stats.sent, foreground: true, now: Date()),
              recovery.accept(service, foreground: true, now: Date()) else { return 1 }
        Thread.sleep(forTimeInterval: 0.5)
        guard Date() < deadline else { return 1 }
        guard let (secondReason, secondStats, state, elapsed) = try attempt(route: route,
                geometry: geometry, service: service, deadline: deadline, ports: ports, scenario: "live"),
              secondReason == .receiverClosed, !secondStats.streaming,
              secondStats.rendered > 0, secondStats.sent > 0, elapsed >= 9.5,
              state.tracking, state.advanced, state.turn,
              !recovery.request(secondReason, sent: secondStats.sent, foreground: true, now: Date()) else { return 1 }
        let output: [String: Any] = [
            "result": "PASS", "rendered": secondStats.rendered, "sent": secondStats.sent,
            "tracking": state.tracking, "advanced": state.advanced,
            "gps_recovered": state.recovered, "reason": "connectionLost",
            "attempts": 2, "first_sent": stats.sent
        ]
        let data = try JSONSerialization.data(withJSONObject: output, options: [.sortedKeys])
        print(String(decoding: data, as: UTF8.self))
        return 0
    }
    guard let (reason, stats, state, _) = try attempt(route: route, geometry: geometry,
            service: service, deadline: deadline, ports: ports, scenario: scenario),
          !stats.streaming, stats.rendered > 0, stats.sent > 0,
          reason == .receiverClosed else { return 1 }
    if scenario == "live" || scenario == "day" || scenario == "gps" {
        guard state.tracking, state.advanced, state.turn else { return 1 }
    }
    if scenario == "gps" {
        guard state.uncertain, state.recovered else { return 1 }
    }
    let output: [String: Any] = [
        "result": "PASS", "rendered": stats.rendered, "sent": stats.sent,
        "tracking": state.tracking, "advanced": state.advanced,
        "gps_recovered": state.recovered, "reason": "connectionLost"
    ]
    let data = try JSONSerialization.data(withJSONObject: output, options: [.sortedKeys])
    print(String(decoding: data, as: UTF8.self))
    return 0
}

do { exit(try run(Array(CommandLine.arguments.dropFirst()))) } catch { exit(1) }
