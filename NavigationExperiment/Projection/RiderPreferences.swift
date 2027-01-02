import Foundation
import NavManeuvers
import NavPlanning

public enum RiderTheme: String, Codable, Sendable {
    case automatic, day, night
}

public struct RiderPreferences: Sendable, Equatable, Codable {
    public var metric = false
    public var automaticRerouting = false
    public var retryOnce = false
    public var mapBudget = 36 {
        didSet { if !Self.validBudgets.contains(mapBudget) { mapBudget = 36 } }
    }
    public var theme: RiderTheme = .automatic

    private static let validBudgets = [12, 36, 72]
    private static let defaultsKey = "Nav12.riderPreferences.v1"

    public init() {}

    public var units: RideUnits { metric ? .metric : .imperial }

    private enum CodingKeys: String, CodingKey {
        case metric, automaticRerouting, retryOnce, mapBudget, theme
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        metric = try values.decodeIfPresent(Bool.self, forKey: .metric) ?? false
        automaticRerouting = try values.decodeIfPresent(Bool.self, forKey: .automaticRerouting) ?? false
        retryOnce = try values.decodeIfPresent(Bool.self, forKey: .retryOnce) ?? false
        let budget = try values.decodeIfPresent(Int.self, forKey: .mapBudget) ?? 36
        mapBudget = Self.validBudgets.contains(budget) ? budget : 36
        theme = try values.decodeIfPresent(RiderTheme.self, forKey: .theme) ?? .automatic
    }

    public static func load(from defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: defaultsKey),
              let preferences = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return preferences
    }

    public func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }

    /// Uses the apparent solar horizon (−0.833°) when a coordinate is available.
    /// Without a fix, use local time from 07:00 through 18:59.
    public func colors(at date: Date, coordinate: RouteCoordinate?) -> CardTheme {
        switch theme {
        case .day: return .daylight
        case .night: return .dark
        case .automatic: break
        }
        guard date.timeIntervalSince1970.isFinite else { return .dark }
        guard let coordinate else {
            let hour = Calendar.current.component(.hour, from: date)
            return (7..<19).contains(hour) ? .daylight : .dark
        }

        // Approximate solar position from Julian centuries. The calculation
        // uses UTC and longitude, and needs no stored location or network data.
        let julianDay = date.timeIntervalSince1970 / 86_400 + 2_440_587.5
        let t = (julianDay - 2_451_545) / 36_525
        let radians = Double.pi / 180
        func normalized(_ degrees: Double) -> Double {
            let value = degrees.truncatingRemainder(dividingBy: 360)
            return value < 0 ? value + 360 : value
        }
        let longitude = normalized(280.46646 + t * (36_000.76983 + 0.0003032 * t)) * radians
        let anomaly = normalized(357.52911 + t * (35_999.05029 - 0.0001537 * t)) * radians
        let eccentricity = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
        let center = sin(anomaly) * (1.914602 - t * (0.004817 + 0.000014 * t))
            + sin(2 * anomaly) * (0.019993 - 0.000101 * t) + sin(3 * anomaly) * 0.000289
        let omega = (125.04 - 1934.136 * t) * radians
        let apparent = longitude + (center - 0.00569 - 0.00478 * sin(omega)) * radians
        let obliquity = (23.439291 - 0.0130042 * t + 0.00256 * cos(omega)) * radians
        let declination = asin(sin(obliquity) * sin(apparent))
        let y = pow(tan(obliquity / 2), 2)
        let equation = y * sin(2 * longitude) - 2 * eccentricity * sin(anomaly)
            + 4 * eccentricity * y * sin(anomaly) * cos(2 * longitude)
            - 0.5 * y * y * sin(4 * longitude) - 1.25 * eccentricity * eccentricity * sin(2 * anomaly)
        let utcMinutes = date.timeIntervalSince1970.truncatingRemainder(dividingBy: 86_400) / 60
        let solarMinutes = utcMinutes + 4 * coordinate.longitude + 4 * equation / radians
        let hourAngle = (solarMinutes / 4 - 180) * radians
        let latitude = coordinate.latitude * radians
        let altitude = sin(latitude) * sin(declination) + cos(latitude) * cos(declination) * cos(hourAngle)
        guard altitude.isFinite else { return .dark }
        return altitude >= sin(-0.833 * radians) ? .daylight : .dark
    }
}
