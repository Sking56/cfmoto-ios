import Foundation
import NavManeuvers
import NavPlanning
import NavProjection
import XCTest

final class RiderPreferencesTests: XCTestCase {
    private func date(_ value: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: value))
    }

    func testDefaultsAndPersistence() throws {
        let suite = "RiderPreferencesTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var preferences = RiderPreferences.load(from: defaults)
        XCTAssertEqual(preferences, RiderPreferences())
        XCTAssertEqual(preferences.units, .imperial)
        XCTAssertEqual(preferences.theme, .automatic)
        preferences.metric = true
        preferences.automaticRerouting = true
        preferences.retryOnce = true
        preferences.mapBudget = 72
        preferences.theme = .night
        preferences.save(to: defaults)
        let restored = RiderPreferences.load(from: defaults)
        XCTAssertEqual(restored, preferences)
        XCTAssertEqual(restored.units, .metric)
    }

    func testBudgetValidationAndOlderPayload() throws {
        var preferences = RiderPreferences()
        for budget in [12, 36, 72] {
            preferences.mapBudget = budget
            XCTAssertEqual(preferences.mapBudget, budget)
        }
        preferences.mapBudget = -1
        XCTAssertEqual(preferences.mapBudget, 36)
        let old = try JSONDecoder().decode(RiderPreferences.self, from: Data(#"{"metric":true,"mapBudget":999}"#.utf8))
        XCTAssertTrue(old.metric)
        XCTAssertEqual(old.mapBudget, 36)
        XCTAssertEqual(old.theme, .automatic)
        XCTAssertFalse(old.automaticRerouting)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any]
        XCTAssertEqual(Set(try XCTUnwrap(json).keys), Set(["metric", "automaticRerouting", "retryOnce", "mapBudget", "theme"]))
    }

    func testSolarThemeUsesDateAndLongitude() throws {
        let preferences = RiderPreferences()
        let noon = try date("2025-03-20T12:00:00Z")
        let midnight = try date("2025-03-20T00:00:00Z")
        let greenwich = try RouteCoordinate(latitude: 0, longitude: 0)
        let opposite = try RouteCoordinate(latitude: 0, longitude: 180)
        XCTAssertEqual(preferences.colors(at: noon, coordinate: greenwich), .daylight)
        XCTAssertEqual(preferences.colors(at: midnight, coordinate: greenwich), .dark)
        XCTAssertEqual(preferences.colors(at: noon, coordinate: opposite), .dark)
        XCTAssertEqual(preferences.colors(at: midnight, coordinate: opposite), .daylight)
    }

    func testPolarSeasonsAndManualOverrides() throws {
        var preferences = RiderPreferences()
        let june = try date("2025-06-21T00:00:00Z")
        let december = try date("2025-12-21T12:00:00Z")
        let north = try RouteCoordinate(latitude: 89, longitude: 0)
        XCTAssertEqual(preferences.colors(at: june, coordinate: north), .daylight)
        XCTAssertEqual(preferences.colors(at: december, coordinate: north), .dark)
        preferences.theme = .day
        XCTAssertEqual(preferences.colors(at: december, coordinate: north), .daylight)
        preferences.theme = .night
        XCTAssertEqual(preferences.colors(at: june, coordinate: nil), .dark)
    }

    func testMissingCoordinateUsesLocalTime() throws {
        let calendar = Calendar.current
        let midday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 3, day: 20, hour: 12)))
        let night = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 3, day: 20, hour: 23)))
        let preferences = RiderPreferences()
        XCTAssertEqual(preferences.colors(at: midday, coordinate: nil), .daylight)
        XCTAssertEqual(preferences.colors(at: night, coordinate: nil), .dark)
    }
}
