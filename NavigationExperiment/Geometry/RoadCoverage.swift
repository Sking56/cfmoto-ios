import Foundation
import NavPlanning

public struct RoadCoverage: Sendable {
    public let map: RoadMap?
    public let ready: Int
    public let cached: Int
    public let total: Int
    public let limited: Bool
}

/// Disk lookup always precedes any network work. Only the caller owns the active route.
public actor RoadLoader {
    private let provider: any RoadProviding
    private let cache: RoadCache
    private var generation = UUID()

    public init(provider: any RoadProviding = CensusRoadProvider(), cache: RoadCache = RoadCache()) {
        self.provider = provider
        self.cache = cache
    }

    public func clear() async throws {
        generation = UUID()
        try await cache.clear()
    }

    public func prepare(_ route: RouteModel, online: Bool,
                        progress: @Sendable (RoadCoverage) async -> Void = { _ in }) async throws -> RoadCoverage {
        try Task.checkCancellation()
        let id = UUID()
        generation = id
        func check() throws {
            try Task.checkCancellation()
            if generation != id { throw CancellationError() }
        }
        let planned = RoadCoveragePlan.cells(for: route, limit: 9)
        let cells = Array(planned.prefix(8))
        var layers: [RoadCell: RoadMap] = [:]
        var saved = 0
        var bytes = 0
        func snapshot() -> RoadCoverage {
            let ordered = cells.compactMap { layers[$0] }
            return RoadCoverage(map: ordered.isEmpty ? nil : RoadMap(layers: ordered),
                                ready: ordered.count, cached: saved, total: cells.count, limited: planned.count > cells.count)
        }
        for cell in cells {
            try check()
            guard let data = await cache.load(cell), bytes + data.count <= 8 * 1024 * 1024,
                  let layer = try? RoadMap(geoJSON: data) else { continue }
            bytes += data.count
            layers[cell] = layer
            saved += 1
        }
        try check()
        await progress(snapshot())
        var failures = 0
        for cell in cells where online && layers[cell] == nil {
            try check()
            do {
                let data = try await provider.fetch(cell)
                try check()
                guard bytes + data.count <= 8 * 1024 * 1024 else { break }
                let layer = try RoadMap(geoJSON: data)
                bytes += data.count
                layers[cell] = layer
                if (try? await cache.store(data, for: cell)) != nil { saved += 1 }
                try check()
                await progress(snapshot())
                failures = 0
            } catch {
                try check()
                failures += 1
                if failures >= 2 || error is URLError { break }
            }
        }
        try check()
        return snapshot()
    }
}
