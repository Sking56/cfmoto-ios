import XCTest
@testable import NavPlanning

final class SearchMappingTests: XCTestCase {
    func testMappingFiltersInvalidAndDeduplicatesInRankOrder() {
        let results = SearchResultMapping.destinations(from: [
            .init(name: " Cafe ", subtitle: " Main St ", latitude: 10, longitude: 20),
            .init(name: "cafe", subtitle: nil, latitude: 10, longitude: 20),
            .init(name: "Cafe", subtitle: nil, latitude: 11, longitude: 20),
            .init(name: "Bad", subtitle: nil, latitude: .nan, longitude: 0),
            .init(name: "Bad", subtitle: nil, latitude: 91, longitude: 0),
            .init(name: " ", subtitle: nil, latitude: 0, longitude: 0)
        ])
        XCTAssertEqual(results.count, 2)
        XCTAssertEqual(results.first?.name, "Cafe")
        XCTAssertEqual(results.first?.subtitle, "Main St")
        XCTAssertEqual(results.last?.coordinate.latitude, 11)
    }

    func testCoordinateBounds() {
        XCTAssertNoThrow(try RouteCoordinate(latitude: -90, longitude: 180))
        XCTAssertThrowsError(try RouteCoordinate(latitude: 0, longitude: .infinity))
        XCTAssertThrowsError(try RouteCoordinate(latitude: 0, longitude: -181))
    }
}
