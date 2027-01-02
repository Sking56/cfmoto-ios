import Foundation

/// Straight-line distance for search results. Uses only the supplied location.
public enum SearchDistance {
    /// Great-circle distance in meters, using the shorter path across the date line.
    static func meters(from origin: RouteCoordinate, to destination: RouteCoordinate) -> Double {
        if abs(origin.latitude) == 90, origin.latitude == destination.latitude { return 0 }
        let radians = Double.pi / 180
        let latitude = (destination.latitude - origin.latitude) * radians
        let longitude = (destination.longitude - origin.longitude)
            .truncatingRemainder(dividingBy: 360) * radians
        let h = pow(sin(latitude / 2), 2)
            + cos(origin.latitude * radians) * cos(destination.latitude * radians) * pow(sin(longitude / 2), 2)
        return 2 * 6_371_000 * asin(sqrt(min(1, max(0, h))))
    }

    public static func label(from origin: RouteCoordinate?, to destination: RouteCoordinate,
                             metric: Bool) -> String? {
        guard let origin else { return nil }
        let meters = meters(from: origin, to: destination)
        guard meters.isFinite else { return nil }
        let distance = meters / (metric ? 1_000 : 1_609.344)
        if distance < 0.1 { return "Nearby" }
        let unit = metric ? "km" : "mi"
        if distance < 9.95 {
            let value = String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), distance)
            return "\(value) \(unit)"
        }
        return "\(Int(distance.rounded())) \(unit)"
    }
}
