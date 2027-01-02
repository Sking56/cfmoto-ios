import Foundation
import NavPlanning
import NavManeuvers

/// Deterministic, local-meter fixtures for the virtual 1 Hz ride probe.
enum Scenario: String, CaseIterable, Sendable {
    case missedTurn = "missed-turn"
    case wrongWay = "wrong-way"
    case gpsLoss = "gps-loss"
    case offline, parking, rejoin

    var seconds: Int {
        switch self {
        case .missedTurn, .wrongWay: return 50
        case .gpsLoss: return 35
        case .offline, .rejoin: return 30
        case .parking: return 25
        }
    }

    private struct Point {
        let east: Double
        let north: Double
        init(_ east: Double, _ north: Double) {
            self.east = east
            self.north = north
        }
    }

    // A small area in San Francisco. The same local frame is used for every
    // route, fix and replacement so the tracker sees consistent geometry.
    private static let latitude = 37.77
    private static let longitude = -122.42
    private static let metersPerDegree = 6_371_000 * Double.pi / 180
    private static let eastScale = metersPerDegree * cos(latitude * .pi / 180)

    private func coordinate(_ p: Point) throws -> RouteCoordinate {
        try RouteCoordinate(latitude: Self.latitude + p.north / Self.metersPerDegree,
                            longitude: Self.longitude + p.east / Self.eastScale)
    }

    private func local(_ coordinate: RouteCoordinate) -> Point {
        Point((coordinate.longitude - Self.longitude) * Self.eastScale,
              (coordinate.latitude - Self.latitude) * Self.metersPerDegree)
    }

    private var turningRoute: Bool { self == .missedTurn || self == .wrongWay }

    private func model(_ coordinates: [RouteCoordinate], name: String) throws -> RouteModel {
        var steps: [RouteStep] = []
        var total = 0.0
        for (index, pair) in zip(coordinates, coordinates.dropFirst()).enumerated() {
            let a = local(pair.0)
            let b = local(pair.1)
            let length = hypot(b.east - a.east, b.north - a.north)
            total += length
            steps.append(try RouteStep(instruction: index == 0 ? "Depart" : "Continue onto next road",
                                       notice: nil, distance: length, coordinates: [pair.0, pair.1]))
        }
        steps.append(try RouteStep(instruction: "Arrive at destination", notice: nil,
                                   distance: 0, coordinates: []))
        return try RouteModel(name: name, coordinates: coordinates, steps: steps,
                              totalDistance: total, expectedTravelTime: total / 10)
    }

    func route() throws -> RouteModel {
        let points = turningRoute
            ? [Point(0, 0), Point(180, 0), Point(180, 180), Point(600, 180)]
            : [Point(0, 0), Point(600, 0)]
        return try model(points.map(coordinate), name: "Original")
    }

    func destination() throws -> Destination {
        try Destination(name: "Harbor destination", subtitle: "Synthetic ride",
                        coordinate: coordinate(Point(600, turningRoute ? 180 : 0)))
    }

    private func position(_ second: Int) -> Point {
        let t = Double(second)
        switch self {
        case .missedTurn:
            // Continue past the north turn, then take the parallel connector.
            return Point(min(360, 10 * t), min(180, max(0, 10 * (t - 36))))
        case .wrongWay:
            // Reverse on the first road, then use a connector west of the start.
            if t <= 12 { return Point(10 * t, 0) }
            let west = max(-60, 120 - 10 * (t - 12))
            let north = min(180, max(0, 10 * (t - 30)))
            return Point(west + max(0, 10 * (t - 48)), north)
        case .gpsLoss:
            // Rejoin during the GPS outage; the first returning fix is on-road.
            let north = max(0, min(60, (t - 2) * 10, (23 - t) * 10))
            return Point(10 * t, north)
        case .offline:
            let north = max(0, min(60, (t - 2) * 10, (26 - t) * 10))
            return Point(10 * t, north)
        case .rejoin:
            let north = max(0, min(60, (t - 2) * 10, (18 - t) * 10))
            return Point(10 * t, north)
        case .parking:
            return Point(5 * t, max(0, 60 - 5 * t))
        }
    }

    /// Seconds are zero-based. Missing samples represent no GPS delivery.
    func sample(second: Int, start: Date) throws -> (RideFix, Double)? {
        guard (0..<seconds).contains(second) else { return nil }
        if self == .gpsLoss && (12...24).contains(second) { return nil }
        let p = position(second)
        let next = position(second + 1)
        let course = (atan2(next.east - p.east, next.north - p.north) * 180 / .pi + 360)
            .truncatingRemainder(dividingBy: 360)
        let speed = hypot(next.east - p.east, next.north - p.north)
        let fix = RideFix(coordinate: try coordinate(p), timestamp: start.addingTimeInterval(Double(second)),
                          accuracy: 3, speed: speed)
        return (fix, course)
    }

    /// Starts at the provider's actual origin. For the two replacement rides,
    /// the connector follows the same geometry as subsequent samples.
    func replacement(from origin: RouteCoordinate) throws -> RouteModel {
        let p = local(origin)
        let waypoints: [Point]
        switch self {
        case .missedTurn:
            waypoints = [Point(360, 0), Point(360, 180), Point(600, 180)]
        case .wrongWay:
            waypoints = [Point(-60, 0), Point(-60, 180), Point(600, 180)]
        default:
            waypoints = [Point(p.east + 40, 0), Point(600, 0)]
        }
        var coordinates = [origin]
        for waypoint in waypoints {
            let next = try coordinate(waypoint)
            if next != coordinates.last { coordinates.append(next) }
        }
        return try model(coordinates, name: "Replacement")
    }
}
