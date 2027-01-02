/// Stable ordering of search results using only a supplied origin.
public enum ResultOrdering {
    public static func nearest(_ results: [Destination], to origin: RouteCoordinate?) -> [Destination] {
        guard let origin else { return results }
        return results.enumerated().map { index, destination in
            (index: index, destination: destination,
             distance: SearchDistance.meters(from: origin, to: destination.coordinate))
        }.sorted {
            if $0.distance != $1.distance { return $0.distance < $1.distance }
            return $0.index < $1.index
        }.map(\.destination)
    }
}
