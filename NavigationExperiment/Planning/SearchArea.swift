import Foundation

/// A geographic viewport. Longitude spans may cross the antimeridian.
public struct SearchArea: Sendable, Equatable {
    public let center: RouteCoordinate
    public let latitudeDelta: Double
    public let longitudeDelta: Double

    public init?(center: RouteCoordinate, latitudeDelta: Double, longitudeDelta: Double) {
        guard latitudeDelta.isFinite, longitudeDelta.isFinite,
              latitudeDelta > 0, latitudeDelta <= 180,
              longitudeDelta > 0, longitudeDelta <= 360 else { return nil }
        self.center = center
        self.latitudeDelta = latitudeDelta
        self.longitudeDelta = longitudeDelta
    }

    public var south: Double { max(-90, center.latitude - latitudeDelta / 2) }
    public var north: Double { min(90, center.latitude + latitudeDelta / 2) }

    public func contains(_ point: RouteCoordinate) -> Bool {
        guard (south...north).contains(point.latitude) else { return false }
        let delta = abs(point.longitude - center.longitude)
        return min(delta, 360 - delta) <= longitudeDelta / 2
    }
}

/// Providers may use a stricter region preference when available.
@MainActor public protocol AreaDestinationSearching: DestinationSearching {
    func search(query: String, in area: SearchArea) async throws -> [Destination]
}
