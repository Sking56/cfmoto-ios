import CoreLocation
import MapKit

@MainActor
public final class MapKitRouteProvider: AvoidanceRouteProviding {
    public init() {}

    public func routes(from: RouteCoordinate, to: Destination) async throws -> [RouteModel] {
        try await routes(from: from, to: to, avoidances: .init())
    }

    public func routes(from: RouteCoordinate, to: Destination, avoidances: RouteAvoidances) async throws -> [RouteModel] {
        try Task.checkCancellation()
        let request = MKDirections.Request()
        request.source = DirectionsAdapter.mapItem(at: from)
        request.destination = DirectionsAdapter.mapItem(at: to.coordinate)
        request.transportType = .automobile
        request.requestsAlternateRoutes = true
        request.tollPreference = avoidances.tolls ? .avoid : .any
        request.highwayPreference = avoidances.highways ? .avoid : .any
        let operation = DirectionsOperation(request: request)
        do {
            let response = try await operation.calculate()
            try Task.checkCancellation()
            guard !response.routes.isEmpty else { throw PlanningError.unavailable }
            return try response.routes.map(DirectionsAdapter.route)
        } catch {
            if Task.isCancelled || (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            if let planningError = error as? PlanningError { throw planningError }
            throw PlanningError.unavailable
        }
    }
}

@MainActor
private final class DirectionsOperation {
    private let directions: MKDirections

    init(request: MKDirections.Request) {
        directions = MKDirections(request: request)
    }

    func calculate() async throws -> MKDirections.Response {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await directions.calculate()
        } onCancel: {
            Task { @MainActor in self.directions.cancel() }
        }
    }
}

@MainActor
enum DirectionsAdapter {
    static func mapItem(at coordinate: RouteCoordinate) -> MKMapItem {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        if #available(iOS 26, macOS 26, *) {
            return MKMapItem(location: location, address: nil)
        } else {
            return MKMapItem(placemark: MKPlacemark(coordinate: location.coordinate))
        }
    }

    static func coordinates(_ polyline: MKPolyline) throws -> [RouteCoordinate] {
        guard polyline.pointCount > 0 else { return [] }
        var values = Array(repeating: CLLocationCoordinate2D(), count: polyline.pointCount)
        polyline.getCoordinates(&values, range: NSRange(location: 0, length: values.count))
        return try values.map {
            do {
                return try RouteCoordinate(latitude: $0.latitude, longitude: $0.longitude)
            } catch {
                throw PlanningError.invalidResponse
            }
        }
    }

    static func step(_ step: MKRoute.Step) throws -> RouteStep {
        do {
            return try RouteStep(
                instruction: step.instructions,
                notice: step.notice,
                distance: step.distance,
                coordinates: coordinates(step.polyline)
            )
        } catch {
            throw PlanningError.invalidResponse
        }
    }

    static func route(_ route: MKRoute) throws -> RouteModel {
        do {
            return try RouteModel(
                name: route.name,
                coordinates: coordinates(route.polyline),
                steps: route.steps.map(step),
                totalDistance: route.distance,
                expectedTravelTime: route.expectedTravelTime
            )
        } catch {
            throw PlanningError.invalidResponse
        }
    }
}
