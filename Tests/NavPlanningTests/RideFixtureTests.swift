import Foundation
import XCTest
import NavPlanning

final class RideFixtureTests: XCTestCase {
    private func meters(_ a: RouteCoordinate, _ b: RouteCoordinate) -> Double {
        let r = Double.pi / 180
        let dLat = (b.latitude - a.latitude) * r
        let dLon = (b.longitude - a.longitude) * r
        let h = pow(sin(dLat / 2), 2)
            + cos(a.latitude * r) * cos(b.latitude * r) * pow(sin(dLon / 2), 2)
        return 12_742_000 * asin(sqrt(min(1, max(0, h))))
    }

    private func ride() throws -> RouteModel {
        // Fixed perturbations model a reproducible, slightly noisy GPS trace.
        let offsets: [(Double, Double, Double, Double)] = [
            (0, 0, 0, 0),
            (0, 0.002, 0.000002, -0.000001),
            (0.002, 0.002, -0.000001, 0.000002),
            (0.002, 0.006, 0.000001, 0),
            (0.003, 0.007, 0, -0.000002),
            (0.004, 0.007, 0.000002, 0),
            (0.0045, 0.0075, 0, 0.000001),
            (0.004, 0.008, -0.000001, 0),
            (0.003, 0.008, 0, -0.000001)
        ]
        var points = try offsets.map { lat, lon, jitterLat, jitterLon in
            try RouteCoordinate(latitude: lat + jitterLat, longitude: lon + jitterLon)
        }
        points.insert(points[2], at: 3)
        let ranges = [0...1, 1...2, 2...4, 4...5, 5...8, 8...9]
        let instructions = ["Turn right", "Turn left", "Take highway exit",
                              "Continue on exit ramp", "Take second exit at roundabout", "Arrive"]
        let steps = try zip(ranges, instructions).map { range, instruction in
            let segment = Array(points[range])
            let distance = zip(segment, segment.dropFirst()).reduce(0.0) { $0 + meters($1.0, $1.1) }
            return try RouteStep(instruction: instruction, notice: nil, distance: distance, coordinates: segment)
        }
        let distance = steps.reduce(0) { $0 + $1.distance }
        return try RouteModel(name: "Offline ride", coordinates: points, steps: steps,
                              totalDistance: distance, expectedTravelTime: distance / 15)
    }

    func testMultiStepRideProducesContinuousDeterministicMotion() throws {
        let route = try ride()
        let simulation = try RouteSimulation(speed: 15, interval: 2, stationarySamples: 3)
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let samples = try simulation.samples(for: route, startingAt: start)
        XCTAssertEqual(samples, try simulation.samples(for: route, startingAt: start))
        XCTAssertGreaterThan(samples.count, 20)
        XCTAssertTrue(samples.prefix(4).allSatisfy { $0.coordinate == route.coordinates[0] })
        XCTAssertEqual(samples.last?.coordinate, route.coordinates.last)
        for (index, sample) in samples.enumerated() {
            XCTAssertEqual(sample.timestamp.timeIntervalSince(start), Double(index) * 2, accuracy: 0.001)
        }
        // Each sample advances at most the configured travel distance, even at bends.
        for (a, b) in zip(samples, samples.dropFirst()) {
            XCTAssertLessThanOrEqual(meters(a.coordinate, b.coordinate), 30.01)
        }
        // Samples should pass close to each maneuver boundary in route order.
        var previousIndex = 0
        for step in route.steps.dropLast() {
            let target = try XCTUnwrap(step.coordinates.last)
            let candidates = samples.indices.filter { $0 >= previousIndex }
            let nearest = try XCTUnwrap(candidates.min {
                meters(samples[$0].coordinate, target) < meters(samples[$1].coordinate, target)
            })
            XCTAssertLessThanOrEqual(meters(samples[nearest].coordinate, target), 15.1)
            previousIndex = nearest
        }
    }

    func testAntimeridianUsesShortCrossing() throws {
        let a = try RouteCoordinate(latitude: 0, longitude: 179.999)
        let b = try RouteCoordinate(latitude: 0, longitude: -179.999)
        let route = try RouteModel(name: "Crossing", coordinates: [a, b], steps: [],
                                   totalDistance: meters(a, b), expectedTravelTime: 20)
        let samples = try RouteSimulation(speed: 50, interval: 1, stationarySamples: 0)
            .samples(for: route, startingAt: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(samples.last?.coordinate, b)
        XCTAssertLessThan(samples.count, 10)
        XCTAssertTrue(samples.allSatisfy { abs($0.coordinate.longitude) > 179.99 })
        for (first, next) in zip(samples, samples.dropFirst()) {
            XCTAssertLessThanOrEqual(meters(first.coordinate, next.coordinate), 50.01)
        }
    }

    func testSampleBudgetRejectsOversizedRide() throws {
        let route = try ride()
        let start = Date(timeIntervalSince1970: 0)
        let tooDense = try RouteSimulation(speed: 0.001, interval: 1)
        XCTAssertThrowsError(try tooDense.samples(for: route, startingAt: start)) {
            XCTAssertEqual($0 as? PlanningError, .invalidInput)
        }
        let stationaryBudget = try RouteSimulation(speed: 15, stationarySamples: 100_000)
        XCTAssertThrowsError(try stationaryBudget.samples(for: route, startingAt: start)) {
            XCTAssertEqual($0 as? PlanningError, .invalidInput)
        }
    }

    func testRepeatedVertexAndStationaryRoute() throws {
        let point = try RouteCoordinate(latitude: 42, longitude: -71)
        let route = try RouteModel(name: "Stopped", coordinates: [point, point, point], steps: [],
                                   totalDistance: 0, expectedTravelTime: 0)
        let samples = try RouteSimulation(stationarySamples: 2)
            .samples(for: route, startingAt: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(samples.map(\.coordinate), [point, point, point])
        XCTAssertEqual(Set(samples.map(\.timestamp)).count, samples.count)
    }
}
