import Foundation

private let earthRadius = 6_371_000.0

private func segmentDistance(_ a: RouteCoordinate, _ b: RouteCoordinate) -> Double {
    let radians = Double.pi / 180
    let dLat = (b.latitude - a.latitude) * radians
    let dLon = (b.longitude - a.longitude) * radians
    let h = pow(sin(dLat / 2), 2)
        + cos(a.latitude * radians) * cos(b.latitude * radians) * pow(sin(dLon / 2), 2)
    return 2 * earthRadius * asin(sqrt(min(1, max(0, h))))
}

private func interpolate(_ a: RouteCoordinate, _ b: RouteCoordinate, fraction: Double) throws -> RouteCoordinate {
    var delta = b.longitude - a.longitude
    if delta > 180 { delta -= 360 }
    if delta < -180 { delta += 360 }
    var longitude = a.longitude + delta * fraction
    if longitude > 180 { longitude -= 360 }
    if longitude < -180 { longitude += 360 }
    return try RouteCoordinate(latitude: a.latitude + (b.latitude - a.latitude) * fraction,
                               longitude: longitude)
}

/// An offline straight-line route provider for development.
@MainActor public struct SyntheticRouteProvider: RouteProviding {
    public let speed: Double

    public init(speed: Double = 10) throws {
        guard speed.isFinite, speed > 0 else { throw PlanningError.invalidInput }
        self.speed = speed
    }

    public func routes(from: RouteCoordinate, to: Destination) async throws -> [RouteModel] {
        let coordinates = [from, to.coordinate]
        let distance = segmentDistance(from, to.coordinate)
        let step = try RouteStep(instruction: "Continue to destination", notice: nil,
                                 distance: distance, coordinates: coordinates)
        return [try RouteModel(name: "Direct", coordinates: coordinates, steps: [step],
                               totalDistance: distance, expectedTravelTime: distance / speed)]
    }
}

public struct SimulatedLocation: Sendable, Equatable {
    public let coordinate: RouteCoordinate
    public let timestamp: Date
}

/// Produces deterministic samples along the route, including an initial stationary period.
public struct RouteSimulation: Sendable {
    public let speed: Double
    public let interval: TimeInterval
    public let stationarySamples: Int

    public init(speed: Double = 10, interval: TimeInterval = 1, stationarySamples: Int = 2) throws {
        guard speed.isFinite, speed > 0, interval.isFinite, interval > 0,
              (speed * interval).isFinite, speed * interval > 0,
              stationarySamples >= 0, stationarySamples <= 100_000 else {
            throw PlanningError.invalidInput
        }
        self.speed = speed
        self.interval = interval
        self.stationarySamples = stationarySamples
    }

    public func samples(for route: RouteModel, startingAt start: Date) throws -> [SimulatedLocation] {
        guard start.timeIntervalSinceReferenceDate.isFinite else { throw PlanningError.invalidInput }
        let points = route.coordinates
        let lengths = zip(points, points.dropFirst()).map { segmentDistance($0.0, $0.1) }
        let total = lengths.reduce(0, +)
        let stride = speed * interval
        let count = ceil(total / stride)
        guard count.isFinite, count <= Double(100_000 - stationarySamples - 1) else {
            throw PlanningError.invalidInput
        }
        var result: [SimulatedLocation] = []
        func append(_ coordinate: RouteCoordinate) throws {
            let offset = Double(result.count) * interval
            let date = start.addingTimeInterval(offset)
            guard date.timeIntervalSinceReferenceDate.isFinite else { throw PlanningError.invalidInput }
            result.append(SimulatedLocation(coordinate: coordinate, timestamp: date))
        }
        for _ in 0..<stationarySamples { try append(points[0]) }
        try append(points[0])
        var segment = 0
        var consumed = 0.0
        if count > 0 {
            for tick in 1...Int(count) {
                if tick == Int(count) {
                    try append(points[points.count - 1])
                    continue
                }
                let distance = Double(tick) * stride
                while segment < lengths.count - 1 && consumed + lengths[segment] <= distance {
                    consumed += lengths[segment]
                    segment += 1
                }
                let fraction = lengths[segment] > 0 ? (distance - consumed) / lengths[segment] : 0
                try append(interpolate(points[segment], points[segment + 1], fraction: min(1, max(0, fraction))))
            }
        }
        return result
    }
}
