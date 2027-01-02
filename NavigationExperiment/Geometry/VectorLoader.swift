import CryptoKit
import Foundation
import NavPlanning

/// Cache-first route preparation and an independently moving, cache-only view.
public actor VectorLoader {
    private struct Layer: Sendable {
        let digest: SHA256.Digest
        let map: RoadMap?
        let jsonSize: Int
    }

    private let provider: any VectorProviding
    private let cache: VectorCache
    private var generation = UUID()
    private var windowGeneration = UUID()
    private var selection: [VectorTile] = []
    private var resident: [VectorTile: Layer] = [:]
    private var pending: Task<Data, Error>?
    private static let tileBytes = 4 * 1024 * 1024
    private static let metadataBytes = 1024 * 1024
    private static let residentBytes = 8 * 1024 * 1024
    private static let expandedRawBytes = 28 * 1024 * 1024
    private static let transferBytes = 36 * 1024 * 1024

    public init(provider: any VectorProviding = OpenFreeMapProvider(), cache: VectorCache = VectorCache()) {
        self.provider = provider
        self.cache = cache
    }

    public func storage() async throws -> (count: Int, bytes: Int) {
        try await cache.storage()
    }

    public func clear() async throws {
        generation = UUID()
        windowGeneration = UUID()
        pending?.cancel()
        pending = nil
        selection = []
        resident.removeAll()
        try await cache.clear()
    }

    private func decode(_ data: Data, tile: VectorTile) throws -> Layer {
        guard data.count <= Self.tileBytes else { throw PlanningError.invalidInput }
        let digest = SHA256.hash(data: data)
        if let layer = resident[tile], layer.digest == digest { return layer }
        let json = try VectorDecoder.geoJSON(data, tile: tile)
        guard json.count <= Self.residentBytes else { throw PlanningError.invalidInput }
        // Empty ocean tiles are valid coverage even though they have no RoadMap.
        let root = try JSONSerialization.jsonObject(with: json) as? [String: Any]
        guard let features = root?["features"] as? [Any] else { throw PlanningError.invalidInput }
        let map = features.isEmpty ? nil : try RoadMap(vectorGeoJSON: json)
        return Layer(digest: digest, map: map, jsonSize: json.count)
    }

    private func retain(_ layer: Layer, for tile: VectorTile) {
        guard selection.contains(tile) else { return }
        // Prefer earlier (center-first) tiles when a window is unusually dense.
        resident[tile] = layer
        var bytes = 0
        for candidate in selection {
            guard let item = resident[candidate] else { continue }
            if item.jsonSize <= Self.residentBytes - bytes {
                bytes += item.jsonSize
            } else {
                resident.removeValue(forKey: candidate)
            }
        }
    }

    private func map(in tiles: [VectorTile]) -> RoadMap? {
        let layers = tiles.compactMap { resident[$0]?.map }
        return layers.isEmpty ? nil : RoadMap(layers: layers)
    }

    /// Reads only the center tile and its neighbors from disk. A newer window
    /// supersedes an older window without cancelling route preparation.
    public func window(near coordinate: RouteCoordinate) async throws -> RoadMap? {
        try Task.checkCancellation()
        let id = UUID()
        windowGeneration = id
        let tiles = VectorTile(coordinate: coordinate)?.neighbors ?? []
        selection = tiles
        let wanted = Set(tiles)
        resident = resident.filter { wanted.contains($0.key) }
        for tile in tiles {
            try Task.checkCancellation()
            if windowGeneration != id { throw CancellationError() }
            let data = await cache.load(tile)
            try Task.checkCancellation()
            if windowGeneration != id { throw CancellationError() }
            if let data, let layer = try? decode(data, tile: tile) {
                retain(layer, for: tile)
            } else {
                resident.removeValue(forKey: tile)
            }
        }
        return map(in: tiles)
    }

    public func prepare(_ route: RouteModel, online: Bool, expanded: Bool = false,
                        progress: @Sendable (RoadCoverage) async -> Void = { _ in }) async throws -> RoadCoverage {
        try Task.checkCancellation()
        pending?.cancel()
        pending = nil
        let id = UUID()
        generation = id
        // A new route (including a manual restart) owns a new initial view.
        // Invalidate any older moving-window read without cancelling this work.
        windowGeneration = UUID()
        func check() throws {
            try Task.checkCancellation()
            if generation != id { throw CancellationError() }
        }

        let plan = VectorPlan.tiles(for: route, expanded: expanded)
        let tiles = plan.tiles
        let startTiles = route.coordinates.first.flatMap { VectorTile(coordinate: $0) }?.neighbors ?? []
        let initial = expanded ? startTiles : tiles
        // Only retain entries that are part of this plan. A later window can
        // independently select additional neighbors from disk.
        selection = initial
        let wanted = Set(initial).intersection(tiles)
        resident = resident.filter { wanted.contains($0.key) }
        let rawLimit = expanded ? Self.expandedRawBytes : Self.residentBytes
        var prepared: [VectorTile: SHA256.Digest] = [:]
        var rawBytes = 0
        var transfer = 0
        var limited = plan.limited

        func snapshot() -> RoadCoverage {
            RoadCoverage(map: map(in: initial), ready: prepared.count, cached: prepared.count,
                         total: tiles.count, limited: limited)
        }

        // Validate each cache entry, keeping only the selected window decoded.
        for tile in tiles {
            try check()
            let data = await cache.load(tile)
            try check()
            guard let data else {
                resident.removeValue(forKey: tile)
                continue
            }
            guard data.count <= rawLimit - rawBytes else {
                resident.removeValue(forKey: tile)
                limited = true
                continue
            }
            guard let layer = try? decode(data, tile: tile) else {
                resident.removeValue(forKey: tile)
                continue
            }
            rawBytes += data.count
            prepared[tile] = layer.digest
            retain(layer, for: tile)
            await progress(snapshot())
            try check()
        }
        await progress(snapshot())
        try check()

        var attempted = Set(prepared.keys)
        var metadataCharged = false
        for tile in tiles where online && !attempted.contains(tile) {
            try check()
            attempted.insert(tile)
            // Reserve the maximum response before each request. The provider
            // retains its metadata template after a successful fetch.
            let metadata = metadataCharged ? 0 : Self.metadataBytes
            let reservation = Self.tileBytes + metadata
            guard reservation <= Self.transferBytes - transfer else { limited = true; break }
            transfer += reservation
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
                guard data.count <= Self.tileBytes else { limited = true; break }
                transfer -= Self.tileBytes - data.count
                metadataCharged = true
                guard data.count <= rawLimit - rawBytes else { limited = true; break }
                let layer = try decode(data, tile: tile)
                rawBytes += data.count
                try await cache.store(data, for: tile)
                try check()
                prepared[tile] = layer.digest
                retain(layer, for: tile)
                await progress(snapshot())
                try check()
            } catch {
                try check()
                pending = nil
                // Do not retry failed requests or repeatedly fetch metadata.
                limited = true
                break
            }
        }

        // Stores can evict entries that existed before preparation. Verify
        // once after all writes, then publish only the surviving entries.
        var verified: [VectorTile: SHA256.Digest] = [:]
        for tile in tiles {
            guard let digest = prepared[tile] else { continue }
            try check()
            let data = await cache.load(tile)
            try check()
            if let data, SHA256.hash(data: data) == digest {
                verified[tile] = digest
            } else {
                resident.removeValue(forKey: tile)
                limited = true
            }
        }
        prepared = verified
        await progress(snapshot())
        try check()
        return snapshot()
    }
}
