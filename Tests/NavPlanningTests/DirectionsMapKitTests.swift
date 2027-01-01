import CoreLocation
import MapKit
import XCTest
@testable import NavPlanning

final class DirectionsMapKitTests: XCTestCase {
    @MainActor
    func testPolylinePreservesCoordinateOrder() throws {
        let points = [
            CLLocationCoordinate2D(latitude: 37.1, longitude: -122.1),
            CLLocationCoordinate2D(latitude: 37.2, longitude: -122.2)
        ]
        let line = MKPolyline(coordinates: points, count: points.count)
        let actual = try DirectionsAdapter.coordinates(line)
        XCTAssertEqual(actual.count, points.count)
        for (coordinate, point) in zip(actual, points) {
            XCTAssertEqual(coordinate.latitude, point.latitude, accuracy: 0.000001)
            XCTAssertEqual(coordinate.longitude, point.longitude, accuracy: 0.000001)
        }
    }

    @MainActor
    func testMapItemUsesRequestedCoordinate() throws {
        let coordinate = try RouteCoordinate(latitude: 48.1, longitude: 11.5)
        let item = DirectionsAdapter.mapItem(at: coordinate)
        if #available(iOS 26, macOS 26, *) {
            XCTAssertEqual(item.location.coordinate.latitude, coordinate.latitude)
            XCTAssertEqual(item.location.coordinate.longitude, coordinate.longitude)
        } else {
            XCTAssertEqual(item.placemark.coordinate.latitude, coordinate.latitude)
            XCTAssertEqual(item.placemark.coordinate.longitude, coordinate.longitude)
        }
    }
}
