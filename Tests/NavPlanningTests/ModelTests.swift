import Foundation
import XCTest
@testable import NavPlanning

final class ModelTests: XCTestCase {
    func testCoordinateValidation() throws {
        _ = try RouteCoordinate(latitude: -90, longitude: 180)
        for (latitude, longitude) in [(91.0, 0.0), (0, -181), (.nan, 0), (0, .infinity)] {
            XCTAssertThrowsError(try RouteCoordinate(latitude: latitude, longitude: longitude)) {
                XCTAssertEqual($0 as? PlanningError, .invalidInput)
            }
        }
    }

    func testModelValidation() throws {
        let point = try RouteCoordinate(latitude: 0, longitude: 0)
        XCTAssertThrowsError(try Destination(name: "  ", subtitle: nil, coordinate: point))
        _ = try Destination(name: "Place", subtitle: nil, coordinate: point)
        _ = try RouteStep(instruction: "", notice: nil, distance: 0, coordinates: [])
        XCTAssertThrowsError(try RouteStep(instruction: "", notice: nil, distance: -1, coordinates: []))
        XCTAssertThrowsError(try RouteStep(instruction: "", notice: nil, distance: .nan, coordinates: []))
        XCTAssertThrowsError(try RouteModel(name: "Route", coordinates: [point], steps: [],
                                            totalDistance: 0, expectedTravelTime: 0))
        XCTAssertThrowsError(try RouteModel(name: "Route", coordinates: [point, point], steps: [],
                                            totalDistance: 0, expectedTravelTime: .infinity))
        _ = try RouteModel(name: "Route", coordinates: [point, point], steps: [],
                           totalDistance: 0, expectedTravelTime: 0)
    }

    @MainActor func testSyntheticRouteAndSimulation() async throws {
        let start = try RouteCoordinate(latitude: 0, longitude: 0)
        let end = try RouteCoordinate(latitude: 0, longitude: 0.001)
        let destination = try Destination(name: "End", subtitle: nil, coordinate: end)
        let provider = try SyntheticRouteProvider()
        let routes = try await provider.routes(from: start, to: destination)
        let route = try XCTUnwrap(routes.first)
        XCTAssertEqual(route.coordinates, [start, end])
        XCTAssertGreaterThan(route.totalDistance, 100)
        let simulation = try RouteSimulation(speed: 25, interval: 2, stationarySamples: 2)
        let epoch = Date(timeIntervalSince1970: 0)
        let samples = try simulation.samples(for: route, startingAt: epoch)
        XCTAssertEqual(samples, try simulation.samples(for: route, startingAt: epoch))
        XCTAssertEqual(samples.prefix(3).map(\.coordinate), [start, start, start])
        XCTAssertEqual(samples.last?.coordinate, end)
        for (index, sample) in samples.enumerated() {
            XCTAssertEqual(sample.timestamp, epoch.addingTimeInterval(Double(index) * 2))
        }
    }

    func testSimulationValidation() throws {
        XCTAssertThrowsError(try RouteSimulation(speed: 0))
        XCTAssertThrowsError(try RouteSimulation(interval: .nan))
        XCTAssertThrowsError(try RouteSimulation(stationarySamples: -1))
    }
}
