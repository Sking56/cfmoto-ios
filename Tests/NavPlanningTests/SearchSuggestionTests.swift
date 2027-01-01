import XCTest
@testable import NavPlanning

@MainActor
private final class SuggestionSearchStub: DestinationSearching {
    private var requests: [String: CheckedContinuation<[Destination], any Error>] = [:]
    private var waiters: [String: CheckedContinuation<Void, Never>] = [:]
    private(set) var queries: [String] = []

    func search(query: String, near: RouteCoordinate?) async throws -> [Destination] {
        // Deliberately ignores cancellation to model a late provider response.
        try await withCheckedThrowingContinuation { continuation in
            requests[query] = continuation
            queries.append(query)
            waiters.removeValue(forKey: query)?.resume()
        }
    }

    func waitForRequest(_ query: String) async {
        if requests[query] != nil { return }
        await withCheckedContinuation { waiters[query] = $0 }
    }

    func finish(_ query: String, with results: [Destination]) {
        requests.removeValue(forKey: query)?.resume(returning: results)
    }
}

final class SearchSuggestionTests: XCTestCase {
    @MainActor
    func testLateResponseCannotReplaceLatestResults() async throws {
        let stub = SuggestionSearchStub()
        let suggestions = SearchSuggestions(searcher: stub, delay: .zero)
        let coordinate = try RouteCoordinate(latitude: 1, longitude: 2)
        let old = try Destination(name: "Old", subtitle: nil, coordinate: coordinate)
        let new = try Destination(name: "New", subtitle: nil, coordinate: coordinate)

        suggestions.update(query: "old")
        let oldTask = suggestions.pendingTask
        await stub.waitForRequest("old")
        suggestions.update(query: "new")
        let newTask = suggestions.pendingTask
        await stub.waitForRequest("new")
        stub.finish("new", with: [new])
        await newTask?.value
        stub.finish("old", with: [old])
        await oldTask?.value
        XCTAssertEqual(suggestions.results, [new])
        XCTAssertNil(suggestions.error)
    }

    @MainActor
    func testCancellationDuringDebouncePreventsSearch() async {
        let stub = SuggestionSearchStub()
        let suggestions = SearchSuggestions(searcher: stub, delay: .seconds(60))
        suggestions.update(query: "coffee")
        let task = suggestions.pendingTask
        suggestions.cancel()
        await task?.value
        XCTAssertTrue(stub.queries.isEmpty)
        XCTAssertTrue(suggestions.results.isEmpty)
        XCTAssertNil(suggestions.error)
    }

    @MainActor
    func testBlankQueryClearsAndIgnoresInflightResponse() async throws {
        let stub = SuggestionSearchStub()
        let suggestions = SearchSuggestions(searcher: stub, delay: .zero)
        let destination = try Destination(name: "Cafe", subtitle: nil,
                                          coordinate: RouteCoordinate(latitude: 1, longitude: 2))
        suggestions.update(query: " cafe ")
        let task = suggestions.pendingTask
        await stub.waitForRequest("cafe")
        suggestions.update(query: "  \n ")
        stub.finish("cafe", with: [destination])
        await task?.value
        XCTAssertEqual(stub.queries, ["cafe"])
        XCTAssertTrue(suggestions.results.isEmpty)
        XCTAssertNil(suggestions.pendingTask)
    }
}
