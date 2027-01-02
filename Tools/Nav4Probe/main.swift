import Foundation
import Network
import os
import NavPlanning
import NavGeometry
import NavManeuvers
@_spi(Testing) import NavProjection

// A forward-only zigzag near the equator. Its length exceeds the longest
// requested ride, and successive legs alternate left and right.
private func makeRoute(latitudeOffset: Double = 0, longitudeOffset: Double = 0) throws -> RouteModel {
    let radius = 6_371_000.0
    let degrees = 180 / Double.pi
    var coordinates = [try RouteCoordinate(latitude: latitudeOffset, longitude: longitudeOffset)]
    var steps: [RouteStep] = []
    var x = 0.0
    var y = 0.0
    var offset = 0.0
    for index in 0..<200 {
        let dx = index == 0 ? 35.0 : 85.0
        let dy = index == 0 ? 0.0 : (index % 2 == 1 ? 85.0 : -85.0)
        x += dx
        y += dy
        let end = try RouteCoordinate(latitude: latitudeOffset + y / radius * degrees,
                                      longitude: longitudeOffset + x / radius * degrees / cos(latitudeOffset / degrees))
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

// Repeated crossings on both sides of the route provide a decoded-image control.
private func streetFixture() throws -> RoadMap {
    let unit = 180 / (Double.pi * 6_371_000)
    var features: [[String: Any]] = []
    for index in -15...20 {
        let a = Double(index) * 55 * unit
        for coordinates in [[[a, -900 * unit], [a, 900 * unit]],
                            [[-900 * unit, a], [1100 * unit, a]]] {
            features.append(["type": "Feature", "properties": ["class": "major", "name": "Crossing \(index)"],
                             "geometry": ["type": "LineString", "coordinates": coordinates]])
        }
    }
    return try RoadMap(geoJSON: JSONSerialization.data(withJSONObject:
        ["type": "FeatureCollection", "features": features]))
}

private func testMap(_ scenario: String) throws -> RoadMap? {
    if scenario == "vector" || scenario == "coverage" {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/Nav7/sample.pbf")
        let json = try VectorDecoder.geoJSON(Data(contentsOf: url), tile: VectorTile(x: 2621, y: 6332))
        return try RoadMap(vectorGeoJSON: json)
    }
    return ["streets", "stationary", "freedrive", "multistop"].contains(scenario) ? try streetFixture() : nil
}

private struct Observations {
    var tracking = false
    var uncertain = false
    var recovered = false
    var advanced = false
    var firstRemaining: Double?
    var firstStep: Int?
    var turn = false
    var earlyTracking = false
    var submittedFix = false
    var periodicCheckpoint = false
    var deviation = false
    var rejected = false
    var accepted = false
    var resumed = false
    var sentAtDeviation = 0
    var sentAtResume = 0
    var coverageSent = 0
    var coverageRemovedAt = 0
    var coverageRestoredAt = 0
    var mapBeforeSent = 0
    var firstGuidanceSent = 0
    var manualMapSent = 0
    var guidanceSent = 0
    var mapAfterSent = 0
    var guidanceAccepted = false
    var arrived = false
    var arrivals = 0
    var multiLastSent = 0
    var leg1Sent = 0
    var firstArrivalSent = 0
    var leg2Sent = 0
    var secondArrivalSent = 0
    var finalMapSent = 0
    var secondAccepted = false
}

private func freeDriveRoute() throws -> RouteModel {
    let a = try RouteCoordinate(latitude: 0, longitude: 0)
    let b = try RouteCoordinate(latitude: 0, longitude: 0.0013)
    return try RouteModel(name: "Free drive arrival", coordinates: [a, b], steps: [
        RouteStep(instruction: "Depart", notice: nil, distance: 145, coordinates: [a, b]),
        RouteStep(instruction: "Arrive at destination", notice: nil, distance: 0, coordinates: [b])
    ], totalDistance: 145, expectedTravelTime: 14.5)
}

// Two short consecutive legs leave several seconds of free map at the end.
private func multiStopRoutes() throws -> (RouteModel, RouteModel) {
    func point(_ meters: Double) throws -> RouteCoordinate {
        try RouteCoordinate(latitude: 0, longitude: meters / 111_194.9266)
    }
    func leg(_ name: String, _ start: Double, _ end: Double) throws -> RouteModel {
        let a = try point(start), b = try point(end)
        return try RouteModel(name: name, coordinates: [a, b], steps: [
            RouteStep(instruction: "Depart", notice: nil, distance: end - start, coordinates: [a, b]),
            RouteStep(instruction: "Arrive at destination", notice: nil, distance: 0, coordinates: [b])
        ], totalDistance: end - start, expectedTravelTime: (end - start) / 8)
    }
    return try (leg("First stop", 0, 60), leg("Second stop", 60, 120))
}

private func attempt(route: RouteModel, geometry: RouteGeometry, service: NWEndpoint,
                     deadline: Date, ports: [UInt16], scenario: String,
                     movementStart: DispatchTime, checkpoint: DashboardCheckpoint? = nil) throws
    -> (RideEnd, RideStats, Observations, TimeInterval)? {
    let replacement = scenario == "reroute" ? try makeRoute(latitudeOffset: 250 / 111_194.9266) : nil
    let replacementGeometry = try replacement.map { try RouteGeometry(route: $0) }
    let done = DispatchSemaphore(value: 0)
    let final = OSAllocatedUnfairLock(initialState: Optional<(RideEnd, RideStats)>.none)
    let observations = OSAllocatedUnfairLock(initialState: Observations())
    let start = DispatchTime.now()
    let map = try testMap(scenario)
    var forcedNight = RiderPreferences()
    forcedNight.theme = .night
    let secondRoute = scenario == "multistop" ? try multiStopRoutes().1 : nil
    let streamHolder = OSAllocatedUnfairLock(initialState: Optional<RideStream>.none)
    defer { streamHolder.withLock { $0 = nil } }
    let arrivalHandler: (@Sendable () -> Void)?
    if let secondRoute {
        arrivalHandler = {
            let first = observations.withLock { state in
                state.arrivals += 1
                if state.arrivals == 1 { state.firstArrivalSent = state.multiLastSent }
                if state.arrivals == 2 { state.secondArrivalSent = state.multiLastSent }
                return state.arrivals == 1
            }
            if first, let stream = streamHolder.withLock({ $0 }) {
                stream.setGuidance(secondRoute) { accepted in
                    observations.withLock { $0.secondAccepted = accepted }
                }
            }
        }
    } else if scenario == "freedrive" {
        arrivalHandler = { observations.withLock { $0.arrived = true } }
    } else {
        arrivalHandler = nil
    }
    let stream = try RideStream(
        route: scenario == "freedrive" ? nil : route, dashboardService: service, deadline: deadline,
        theme: scenario == "day" ? .daylight : .dark,
        checkpoint: checkpoint, roadMap: map,
        preferences: scenario == "freedrive" || scenario == "multistop" ? forcedNight : nil,
        onArrival: arrivalHandler,
        update: { stats in
            observations.withLock { state in
                if stats.checkpoint != nil { state.periodicCheckpoint = true }
                if scenario == "coverage" { state.coverageSent = stats.sent }
                if scenario == "multistop", stats.streaming {
                    state.multiLastSent = stats.sent
                    if stats.mapOnly && state.arrivals == 2 && state.finalMapSent == 0 {
                        state.finalMapSent = stats.sent
                    } else if !stats.mapOnly && stats.card?.progress.status == .tracking {
                        if state.arrivals == 0 && state.leg1Sent == 0 { state.leg1Sent = stats.sent }
                        if state.arrivals == 1 && state.secondAccepted && state.leg2Sent == 0 {
                            state.leg2Sent = stats.sent
                        }
                    }
                }
                if scenario == "freedrive", stats.streaming {
                    if stats.mapOnly {
                        if state.arrived && state.guidanceSent > 0 { if state.mapAfterSent == 0 { state.mapAfterSent = stats.sent } }
                        else if state.firstGuidanceSent == 0 { state.mapBeforeSent = stats.sent }
                        else if !state.arrived { state.manualMapSent = stats.sent }
                        return
                    }
                    if stats.card?.progress.status == .tracking {
                        if state.manualMapSent == 0 { state.firstGuidanceSent = stats.sent }
                        else { state.guidanceSent = stats.sent }
                    }
                }
                guard let card = stats.card else { return }
                let progress = card.progress
                if scenario == "reroute" {
                    if progress.status == .offRoute && !state.deviation && stats.streaming {
                        state.deviation = true
                        state.sentAtDeviation = stats.sent
                    }
                    if state.accepted && !state.resumed && progress.status == .tracking && stats.streaming &&
                        stats.sent > state.sentAtDeviation {
                        state.resumed = true
                        state.sentAtResume = stats.sent
                    }
                }
                if progress.status == .uncertain && state.tracking {
                    state.uncertain = true
                }
                if progress.status == .tracking {
                    state.tracking = true
                    if checkpoint != nil && !state.submittedFix {
                        state.earlyTracking = true
                    }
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
    if secondRoute != nil { streamHolder.withLock { $0 = stream } }
    stream.startLoopback(ports: ports)
    var sample = 0
    var replacementRequested = false
    var guidancePhase = 0
    var coveragePhase = 0
    while Date() < deadline {
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9
        let movementElapsed = Double(DispatchTime.now().uptimeNanoseconds - movementStart.uptimeNanoseconds) / 1e9
        if scenario == "coverage", let map {
            // Keep each phase long enough to observe independently in decoded video.
            if coveragePhase == 0 && elapsed >= 6 {
                observations.withLock { $0.coverageRemovedAt = $0.coverageSent }
                stream.updateRoadMap(nil)
                coveragePhase = 1
            } else if coveragePhase == 1 && elapsed >= 12 {
                observations.withLock { $0.coverageRestoredAt = $0.coverageSent }
                stream.updateRoadMap(map)
                coveragePhase = 2
            }
        }
        let distance = scenario == "stationary" ? 0 : movementElapsed * 10
        if scenario == "multistop" {
            let coordinate = try RouteCoordinate(latitude: 0, longitude: elapsed * 8 / 111_194.9266)
            stream.receive(RideFix(coordinate: coordinate, timestamp: Date(), accuracy: 3, speed: 8), course: 90)
        } else if scenario == "freedrive" {
            let coordinate = try RouteCoordinate(latitude: 0, longitude: movementElapsed * 10 / 111_194.9266)
            stream.receive(RideFix(coordinate: coordinate, timestamp: Date(), accuracy: 3, speed: 10), course: 90)
            if guidancePhase == 0, elapsed >= 3, observations.withLock({ $0.mapBeforeSent > 0 }) {
                guidancePhase = 1
                stream.setGuidance(route) { _ in }
            } else if guidancePhase == 1, elapsed >= 6, observations.withLock({ $0.firstGuidanceSent > 0 }) {
                guidancePhase = 2
                stream.setGuidance(nil) { _ in }
            } else if guidancePhase == 2, elapsed >= 9, observations.withLock({ $0.manualMapSent > 0 }) {
                guidancePhase = 3
                stream.setGuidance(route) { accepted in observations.withLock { $0.guidanceAccepted = accepted } }
            }
        } else if !(checkpoint != nil && elapsed < 1.5) && !(scenario == "gps" && elapsed >= 3 && elapsed < 17) {
            let movingGeometry = scenario == "reroute" && elapsed >= 4
                ? (replacementGeometry ?? geometry) : geometry
            let coordinate = movingGeometry.coordinate(at: distance)
            let fix = RideFix(coordinate: coordinate, timestamp: Date(), accuracy: 3, speed: scenario == "stationary" ? 0 : 10)
            let course = movingGeometry.bearing(at: distance)
            observations.withLock { $0.submittedFix = true }
            stream.receive(fix, course: course)
            if let replacement, !replacementRequested, elapsed >= 6,
               observations.withLock({ $0.deviation }) {
                replacementRequested = true
                // Both requests follow this fix on the stream queue. The original
                // route cannot track the parallel fix and must be rejected.
                stream.replaceRoute(route, fix: fix, course: course) { accepted in
                    observations.withLock { $0.rejected = !accepted }
                }
                stream.replaceRoute(replacement, fix: fix, course: course) { accepted in
                    observations.withLock { $0.accepted = accepted }
                }
            }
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

private func dashboardReady(_ stats: RideStats) -> Bool {
    guard let dashboard = stats.dashboard else { return false }
    return dashboard.wakeAccepted && dashboard.handshakeTotal > 0 &&
        dashboard.handshakeSteps == dashboard.handshakeTotal && dashboard.videoPulled
}

private func run(_ args: [String]) throws -> Int32 {
    guard args.count == 6, ["live", "day", "gps", "disconnect", "stall", "retry", "reroute", "streets", "stationary", "vector", "coverage", "freedrive", "multistop"].contains(args[0]),
          let seconds = Int(args[1]), (5...1800).contains(seconds) else { return 1 }
    let ports = args.dropFirst(2).compactMap { UInt16($0) }
    guard args[0] != "reroute" || (12...16).contains(seconds),
          args[0] != "coverage" || (16...22).contains(seconds),
          args[0] != "freedrive" || (16...22).contains(seconds),
          args[0] != "multistop" || (18...22).contains(seconds) else { return 1 }
    guard ports.count == 4, ports.allSatisfy({ $0 > 0 }) else { return 1 }
    let scenario = args[0]
    let route = scenario == "multistop" ? try multiStopRoutes().0 : scenario == "freedrive" ? try freeDriveRoute() : scenario == "vector" || scenario == "coverage"
        ? try makeRoute(latitudeOffset: 37.779398571318765, longitudeOffset: -122.398681640625)
        : try makeRoute()
    let geometry = try RouteGeometry(route: route)
    let service = NWEndpoint.service(name: "NAV-4E", type: "_easyconn._tcp",
                                     domain: "local.", interface: nil)
    let deadline = Date().addingTimeInterval(TimeInterval(seconds + 20))
    let movementStart = DispatchTime.now()
    if scenario == "retry" {
        var recovery = DashboardRecovery(service: service, deadline: deadline, enabled: true)
        guard let (reason, stats, firstState, _) = try attempt(route: route, geometry: geometry,
                service: service, deadline: deadline, ports: ports, scenario: scenario, movementStart: movementStart),
              reason == .receiverClosed, !stats.streaming, stats.sent > 0, !firstState.periodicCheckpoint,
              let checkpoint = stats.checkpoint,
              recovery.request(reason, sent: stats.sent, foreground: true, now: Date()),
              recovery.accept(service, foreground: true, now: Date()) else { return 1 }
        Thread.sleep(forTimeInterval: 0.5)
        guard Date() < deadline else { return 1 }
        guard let (secondReason, secondStats, state, elapsed) = try attempt(route: route,
                geometry: geometry, service: service, deadline: deadline, ports: ports, scenario: "live",
                movementStart: movementStart, checkpoint: checkpoint),
              secondReason == .receiverClosed, !secondStats.streaming,
              secondStats.rendered > 0, secondStats.sent > 0, elapsed >= 9.5,
              state.tracking, state.earlyTracking, !state.periodicCheckpoint, state.advanced, state.turn,
              dashboardReady(secondStats),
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
            service: service, deadline: deadline, ports: ports, scenario: scenario, movementStart: movementStart),
          !state.periodicCheckpoint, !stats.streaming, stats.rendered > 0, stats.sent > 0,
          reason == .receiverClosed else { return 1 }
    if scenario == "reroute" {
        guard dashboardReady(stats), state.deviation, state.rejected, state.accepted, state.resumed,
              stats.sent > state.sentAtResume else { return 1 }
    }
    if scenario == "stationary" {
        guard dashboardReady(stats), state.tracking, stats.sent >= 30, stats.rendered <= 4 else { return 1 }
    }
    if scenario == "coverage" {
        guard dashboardReady(stats), state.tracking, state.advanced, state.turn,
              stats.mapFrames.detailed > 0, stats.mapFrames.routeOnly > 0, stats.mapFrames.restorations == 1,
              state.coverageRemovedAt > 0, state.coverageRestoredAt > state.coverageRemovedAt,
              stats.sent > state.coverageRestoredAt else { return 1 }
    }
    if scenario == "multistop" {
        guard dashboardReady(stats), state.secondAccepted, state.arrivals == 2, stats.mapOnly,
              state.leg1Sent > 0, state.firstArrivalSent > state.leg1Sent,
              state.leg2Sent > state.firstArrivalSent, state.secondArrivalSent > state.leg2Sent,
              state.finalMapSent > state.secondArrivalSent, stats.sent > state.finalMapSent else { return 1 }
    }
    if scenario == "freedrive" {
        guard dashboardReady(stats), state.guidanceAccepted, state.arrived,
              state.mapBeforeSent > 0, state.firstGuidanceSent > state.mapBeforeSent,
              state.manualMapSent > state.firstGuidanceSent, state.guidanceSent > state.manualMapSent,
              state.mapAfterSent > state.guidanceSent, stats.sent > state.mapAfterSent, stats.mapOnly else { return 1 }
    }
    if scenario == "vector" || scenario == "live" || scenario == "streets" || scenario == "day" || scenario == "gps" {
        guard dashboardReady(stats), state.tracking, state.advanced, state.turn else { return 1 }
    }
    if scenario == "gps" {
        guard state.uncertain, state.recovered else { return 1 }
    }
    var output: [String: Any] = [
        "result": "PASS", "rendered": stats.rendered, "sent": stats.sent,
        "tracking": state.tracking, "advanced": state.advanced,
        "gps_recovered": state.recovered, "reason": "connectionLost"
    ]
    if scenario == "coverage" {
        output["map_removed_at_sent"] = state.coverageRemovedAt
        output["map_restored_at_sent"] = state.coverageRestoredAt
        output["attempts"] = 1
    }
    if scenario == "multistop" {
        output["leg1_sent"] = state.leg1Sent
        output["first_arrival_sent"] = state.firstArrivalSent
        output["leg2_sent"] = state.leg2Sent
        output["second_arrival_sent"] = state.secondArrivalSent
        output["final_map_sent"] = state.finalMapSent
        output["arrivals"] = state.arrivals
        output["attempts"] = 1
    }
    if scenario == "freedrive" {
        output["map_before_sent"] = state.mapBeforeSent
        output["first_guidance_sent"] = state.firstGuidanceSent
        output["manual_map_sent"] = state.manualMapSent
        output["guidance_sent"] = state.guidanceSent
        output["map_after_sent"] = state.mapAfterSent
        output["attempts"] = 1
        output["arrived"] = state.arrived
    }
    if scenario == "reroute" {
        output["reroute_rejected"] = state.rejected
        output["reroute_accepted"] = state.accepted
        output["reroute_resumed"] = state.resumed
        output["attempts"] = 1
        output["sent_at_deviation"] = state.sentAtDeviation
        output["sent_at_resume"] = state.sentAtResume
    }
    let data = try JSONSerialization.data(withJSONObject: output, options: [.sortedKeys])
    print(String(decoding: data, as: UTF8.self))
    return 0
}

do { exit(try run(Array(CommandLine.arguments.dropFirst()))) } catch { exit(1) }
