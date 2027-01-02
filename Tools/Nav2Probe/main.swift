import Foundation
import NavPlanning
import NavManeuvers
@_spi(Testing) import NavProjection
import os

// Loopback only. Exercise the same sender and freshness clock used by the phone.
func run(_ args: [String]) throws -> Int32 {
    guard args.count == 5, ["live", "disconnect"].contains(args[0]) else { return 1 }
    let ports = args.dropFirst().compactMap { UInt16($0) }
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
    let stream = try RideStream(route: route, code: "", deadline: Date().addingTimeInterval(24), update: { stats in
        if stats.card?.maneuver.kind == .left { sawTurn.withLock { $0 = true } }
    }, completed: { end, stats in
        final.withLock { $0 = (end, stats) }
        done.signal()
    })
    let trace = try RouteSimulation(speed: 10, interval: 0.2, stationarySamples: 0)
        .samples(for: route, startingAt: Date())
    stream.startLoopback(ports: ports)
    for sample in trace {
        stream.receive(RideFix(coordinate: sample.coordinate, timestamp: Date(), accuracy: 3, speed: 10))
        if done.wait(timeout: .now() + .milliseconds(200)) == .success { break }
    }
    guard let (reason, stats) = final.withLock({ $0 }), reason == .receiverClosed,
          !stats.streaming, stats.sent > 0 else { return 1 }
    if args[0] == "live" {
        guard sawTurn.withLock({ $0 }), stats.card?.maneuver.kind == .arrive,
              stats.card?.progress.status == .tracking else { return 1 }
    }
    print(#"{"reason":"connectionLost","rendered":\#(stats.rendered),"sent":\#(stats.sent)}"#)
    return 0
}

do { exit(try run(Array(CommandLine.arguments.dropFirst()))) } catch { exit(1) }
