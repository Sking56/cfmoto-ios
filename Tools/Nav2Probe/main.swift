import Foundation
import NavPlanning
import NavManeuvers
@_spi(Testing) import NavProjection
import os

// Loopback only. Exercise the same sender and freshness clock used by the phone.
func run(_ args: [String]) throws -> Int32 {
    let movingRoute = args.last == "--moving-route"
    let positional = movingRoute ? Array(args.dropLast()) : args
    guard positional.count == 5, ["live", "disconnect"].contains(positional[0]) else { return 1 }
    let ports = positional.dropFirst().compactMap { UInt16($0) }
    guard ports.count == 4 else { return 1 }
    let a = try RouteCoordinate(latitude: 0, longitude: 0)
    let b = try RouteCoordinate(latitude: 0, longitude: 0.00022)
    let c = try RouteCoordinate(latitude: 0.002, longitude: 0.00022)
    let route = try RouteModel(name: "Loopback", coordinates: [a,b,c], steps: [
        RouteStep(instruction: "Depart", notice: nil, distance: 24, coordinates: [a,b]),
        RouteStep(instruction: "Turn left onto Cedar Avenue", notice: nil, distance: 222, coordinates: [b,c]),
        RouteStep(instruction: "Arrive at destination", notice: nil, distance: 0, coordinates: [c])
    ], totalDistance: 246, expectedTravelTime: 25)
    let done = DispatchSemaphore(value: 0)
    let final = OSAllocatedUnfairLock(initialState: Optional<(RideEnd, RideStats)>.none)
    let sawTurn = OSAllocatedUnfairLock(initialState: false)
    let tracking = OSAllocatedUnfairLock(initialState: (first: Double?.none, advanced: false))
    let stream = try RideStream(route: route, code: "", deadline: Date().addingTimeInterval(24), movingRoute: movingRoute, update: { stats in
        if stats.card?.maneuver.kind == .left { sawTurn.withLock { $0 = true } }
        if let progress = stats.card?.progress, progress.status == .tracking {
            tracking.withLock {
                if let first = $0.first {
                    if first - progress.remaining > 5 { $0.advanced = true }
                } else { $0.first = progress.remaining }
            }
        }
    }, completed: { end, stats in
        final.withLock { $0 = (end, stats) }
        done.signal()
    })
    let trace = try RouteSimulation(speed: 10, interval: 0.2, stationarySamples: 0)
        .samples(for: route, startingAt: Date())
    stream.startLoopback(ports: ports)
    for (index, sample) in trace.enumerated() {
        let fix = RideFix(coordinate: sample.coordinate, timestamp: Date(), accuracy: 3, speed: 10)
        if movingRoute {
            let next = trace[min(index + 1, trace.count - 1)].coordinate
            let current = sample.coordinate
            let radians = Double.pi / 180
            let lat1 = current.latitude * radians
            let lat2 = next.latitude * radians
            let delta = (next.longitude - current.longitude) * radians
            let bearing = atan2(sin(delta) * cos(lat2), cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(delta)) / radians
            stream.receive(fix, course: (bearing + 360).truncatingRemainder(dividingBy: 360))
        } else {
            stream.receive(fix)
        }
        if done.wait(timeout: .now() + .milliseconds(200)) == .success { break }
    }
    guard let (reason, stats) = final.withLock({ $0 }), reason == .receiverClosed,
          !stats.streaming, stats.sent > 0 else { return 1 }
    if movingRoute && positional[0] == "live" {
        guard sawTurn.withLock({ $0 }), tracking.withLock({ $0.advanced }) else { return 1 }
    }
    if positional[0] == "live" && !movingRoute {
        guard sawTurn.withLock({ $0 }), stats.card?.maneuver.kind == .arrive,
              stats.card?.progress.status == .tracking else { return 1 }
    }
    print(#"{"reason":"connectionLost","rendered":\#(stats.rendered),"sent":\#(stats.sent)}"#)
    return 0
}

do { exit(try run(Array(CommandLine.arguments.dropFirst()))) } catch { exit(1) }
