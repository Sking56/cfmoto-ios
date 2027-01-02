import Foundation
import MapKit

@MainActor
public final class MapKitDestinationSearch: AreaDestinationSearching {
    public init() {}

    public func search(query: String, near: RouteCoordinate?) async throws -> [Destination] {
        try await search(query: query, near: near, area: nil)
    }

    public func search(query: String, in area: SearchArea) async throws -> [Destination] {
        try await search(query: query, near: area.center, area: area)
    }

    private func search(query: String, near: RouteCoordinate?, area: SearchArea?) async throws -> [Destination] {
        try Task.checkCancellation()
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, query.count <= 256 else { throw PlanningError.invalidInput }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = [.address, .pointOfInterest]
        if let area {
            request.region = MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: (area.south + area.north) / 2,
                                               longitude: area.center.longitude),
                span: MKCoordinateSpan(latitudeDelta: area.north - area.south,
                                       longitudeDelta: area.longitudeDelta)
            )
            if #available(iOS 18.0, macOS 15.0, *) {
                request.regionPriority = .required
            }
        } else if let near {
            // A hint only. Keep distant address results available.
            request.region = MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: near.latitude, longitude: near.longitude),
                latitudinalMeters: 20_000, longitudinalMeters: 20_000
            )
        }
        let operation = SearchOperation(request: request)
        do {
            let response = try await operation.start()
            try Task.checkCancellation()
            var candidates: [SearchResultMapping.Candidate] = []
            for item in response.mapItems {
                let coordinate: CLLocationCoordinate2D
                let subtitle: String?
                if #available(iOS 26.0, macOS 26.0, *) {
                    coordinate = item.location.coordinate
                    subtitle = item.address?.fullAddress
                } else {
                    coordinate = item.placemark.coordinate
                    subtitle = item.placemark.title
                }
                candidates.append(.init(name: item.name, subtitle: subtitle,
                                        latitude: coordinate.latitude, longitude: coordinate.longitude))
            }
            let destinations = SearchResultMapping.destinations(from: candidates)
            return area.map { region in destinations.filter { region.contains($0.coordinate) } } ?? destinations
        } catch {
            if Task.isCancelled { throw CancellationError() }
            if let error = error as? MKError, error.code == .placemarkNotFound { return [] }
            throw PlanningError.unavailable
        }
    }
}

@MainActor
private final class SearchOperation {
    private let search: MKLocalSearch

    init(request: MKLocalSearch.Request) {
        search = MKLocalSearch(request: request)
    }

    func start() async throws -> MKLocalSearch.Response {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await search.start()
        } onCancel: {
            Task { @MainActor in self.search.cancel() }
        }
    }
}

// Kept independent of MapKit responses so mapping can be exercised offline.
enum SearchResultMapping {
    struct Candidate {
        let name: String?
        let subtitle: String?
        let latitude: Double
        let longitude: Double
    }

    static func destinations(from candidates: [Candidate]) -> [Destination] {
        var seen: [Destination] = []
        for candidate in candidates {
            guard let name = candidate.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty,
                  let coordinate = try? RouteCoordinate(latitude: candidate.latitude, longitude: candidate.longitude)
            else { continue }
            let subtitle = candidate.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let destination = try? Destination(name: name, subtitle: subtitle?.isEmpty == true ? nil : subtitle,
                                                     coordinate: coordinate) else { continue }
            // Preserve ranking and collapse repeated names at the same location.
            if seen.contains(where: {
                $0.name.caseInsensitiveCompare(name) == .orderedSame && $0.coordinate == coordinate
            }) { continue }
            seen.append(destination)
        }
        return seen
    }
}
