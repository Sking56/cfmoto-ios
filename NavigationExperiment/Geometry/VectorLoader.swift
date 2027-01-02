import CryptoKit
import Foundation
import NavPlanning

/// Cache-first, bounded vector coverage. Starting a preparation supersedes the previous one.
public actor VectorLoader {
    private struct Layer: Sendable {
        let digest: SHA256.Digest
        let map: RoadMap
        let jsonSize: Int
    }

    private let provider: any VectorProviding
    private let cache: VectorCache
    private var generation = UUID()
    private var pending: Task<Data, Error>?
    private var retained: [VectorTile: Layer] = [:]
    private static let tileBytes = 4 * 1024 * 1024
    private static let totalBytes = 8 * 1024 * 1024

    public init(provider: any VectorProviding = OpenFreeMapProvider(), cache: VectorCache = VectorCache()) {
        self.provider = provider
        self.cache = cache
    }

    public func clear() async throws {
        generation = UUID()
        pending?.cancel()
        pending = nil
        retained.removeAll()
        try await cache.clear()
    }

    public func prepare(_ route: RouteModel, online: Bool,
                        progress: @Sendable (RoadCoverage) async -> Void = { _ in }) async throws -> RoadCoverage {
        try Task.checkCancellation()
        pending?.cancel()
        pending = nil
        let id = UUID()
        generation = id
        func check() throws {
            try Task.checkCancellation()
            if generation != id { throw CancellationError() }
        }

        let plan = VectorPlan.tiles(for: route)
        let tiles = plan.tiles
        var layers: [VectorTile: Layer] = [:]
        var saved = 0
        var rawBytes = 0
        var jsonBytes = 0
        var limited = plan.limited

        func snapshot() -> RoadCoverage {
            let ordered = tiles.compactMap { layers[$0]?.map }
            return RoadCoverage(map: ordered.isEmpty ? nil : RoadMap(layers: ordered),
                                ready: ordered.count, cached: saved, total: tiles.count, limited: limited)
        }

        // Validate cached PBF before publishing it. Reuse decoded maps only for identical bytes.
        func decode(_ data: Data, tile: VectorTile) throws -> (Layer, Int) {
            guard data.count <= Self.tileBytes else { throw PlanningError.invalidInput }
            let digest = SHA256.hash(data: data)
            if let layer = retained[tile], layer.digest == digest {
                // Keep the decoded size in the retained layer for accurate budgeting.
                return (layer, layer.jsonSize)
            }
            let json = try VectorDecoder.geoJSON(data, tile: tile)
            guard json.count <= Self.totalBytes else { throw PlanningError.invalidInput }
            return (Layer(digest: digest, map: try RoadMap(vectorGeoJSON: json), jsonSize: json.count), json.count)
        }

        func add(_ layer: Layer, jsonSize: Int, rawSize: Int, tile: VectorTile) -> Bool {
            guard rawSize <= Self.totalBytes - rawBytes, jsonSize <= Self.totalBytes - jsonBytes else {
                limited = true
                return false
            }
            rawBytes += rawSize
            jsonBytes += jsonSize
            layers[tile] = layer
            return true
        }

        for tile in tiles {
            try check()
            let data = await cache.load(tile)
            try check()
            guard let data, let (layer, size) = try? decode(data, tile: tile),
                  add(layer, jsonSize: size, rawSize: data.count, tile: tile) else { continue }
            saved += 1
        }
        try check()
        retained = layers
        await progress(snapshot())
        try check()

        var failures = 0
        for tile in tiles where online && layers[tile] == nil {
            try check()
            do {
                let fetch = Task { [provider] in
                    try Task.checkCancellation()
                    return try await provider.fetch(tile)
                }
                pending = fetch
                let data = try await withTaskCancellationHandler {
                    try await fetch.value
                } onCancel: {
                    fetch.cancel()
                }
                try check()
                pending = nil
                let (layer, size) = try decode(data, tile: tile)
                guard add(layer, jsonSize: size, rawSize: data.count, tile: tile) else { continue }
                let stored: Void? = try? await cache.store(data, for: tile)
                try check()
                if stored != nil { saved += 1 }
                retained = layers
                await progress(snapshot())
                try check()
                failures = 0
            } catch {
                try check()
                pending = nil
                failures += 1
                if failures >= 2 || error is URLError { break }
            }
        }
        try check()
        return snapshot()
    }
}
