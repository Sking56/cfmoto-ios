import Foundation

public struct RouteCoordinate: Sendable, Equatable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) throws {
        guard latitude.isFinite, longitude.isFinite,
              (-90...90).contains(latitude), (-180...180).contains(longitude) else {
            throw PlanningError.invalidInput
        }
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct Destination: Sendable, Equatable {
    public let name: String
    public let subtitle: String?
    public let coordinate: RouteCoordinate

    public init(name: String, subtitle: String?, coordinate: RouteCoordinate) throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw PlanningError.invalidInput
        }
        self.name = name
        self.subtitle = subtitle
        self.coordinate = coordinate
    }
}

public struct RouteStep: Sendable, Equatable {
    public let instruction: String
    public let notice: String?
    public let distance: Double
    public let coordinates: [RouteCoordinate]

    public init(instruction: String, notice: String?, distance: Double, coordinates: [RouteCoordinate]) throws {
        guard distance.isFinite, distance >= 0 else { throw PlanningError.invalidInput }
        self.instruction = instruction
        self.notice = notice
        self.distance = distance
        self.coordinates = coordinates
    }
}

public struct RouteModel: Sendable, Equatable {
    public let name: String
    public let coordinates: [RouteCoordinate]
    public let steps: [RouteStep]
    public let totalDistance: Double
    public let expectedTravelTime: TimeInterval

    public init(name: String, coordinates: [RouteCoordinate], steps: [RouteStep],
                totalDistance: Double, expectedTravelTime: TimeInterval) throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              coordinates.count >= 2, totalDistance.isFinite, totalDistance >= 0,
              expectedTravelTime.isFinite, expectedTravelTime >= 0 else {
            throw PlanningError.invalidInput
        }
        self.name = name
        self.coordinates = coordinates
        self.steps = steps
        self.totalDistance = totalDistance
        self.expectedTravelTime = expectedTravelTime
    }
}
