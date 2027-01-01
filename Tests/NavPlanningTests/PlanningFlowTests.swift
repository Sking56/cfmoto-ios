import XCTest
@testable import NavPlanning

private struct FixtureSearch: DestinationSearching {
    func search(query: String, near: RouteCoordinate?) async throws -> [Destination] {
        guard let near, query == "Demo" else { return [] }
        return SearchResultMapping.destinations(from: [
            .init(name: "Demo", subtitle: nil, latitude: near.latitude + 0.001, longitude: near.longitude)
        ])
    }
}

final class PlanningFlowTests: XCTestCase {
    @MainActor func testSuggestionThroughSimulatedArrival() async throws {
        let origin = try RouteCoordinate(latitude: 1, longitude: 2)
        let search = SearchSuggestions(searcher: FixtureSearch(), delay: .zero)
        search.update(query: " Demo ", near: origin)
        await search.pendingTask?.value
        let destination = try XCTUnwrap(search.results.first)
        let planner = RoutePlanner(provider: try SyntheticRouteProvider())
        await planner.calculate(from: origin, to: destination)
        guard case let .ready(target, choices, index) = planner.state else {
            return XCTFail("Expected route choices")
        }
        XCTAssertEqual(target, destination)
        let route = choices[index]
        let trace = try RouteSimulation().samples(for: route, startingAt: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(trace.first?.coordinate, origin)
        XCTAssertEqual(trace.last?.coordinate, destination.coordinate)
        XCTAssertEqual(route.steps.last?.coordinates.last, destination.coordinate)
    }

    @MainActor func testInvalidSearchRejectedBeforeNetwork() async throws {
        for query in ["   ", String(repeating: "a", count: 257)] {
            do {
                _ = try await MapKitDestinationSearch().search(query: query, near: nil)
                XCTFail("Invalid query accepted")
            } catch {
                XCTAssertEqual(error as? PlanningError, .invalidInput)
            }
        }
    }
}
