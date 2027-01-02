import Foundation

/// Raw, uncompressed vector tiles in their own cache namespace.
public actor VectorCache {
    private let storage: RoadCache

    public init(directory: URL? = nil) {
        storage = RoadCache(directory: directory, namespace: "NavVectorCache",
                            suffix: "vectorcache", magic: Data("VCCACHE1".utf8))
    }

    private func key(_ tile: VectorTile) -> String {
        "xyz14-v1-\(tile.x)-\(tile.y)"
    }

    public func load(_ tile: VectorTile, now: Date = Date()) async -> Data? {
        await storage.load(key: key(tile), now: now)
    }

    public func store(_ data: Data, for tile: VectorTile, now: Date = Date()) async throws {
        try await storage.store(data, key: key(tile), now: now)
    }

    public func storage(now: Date = Date()) async throws -> (count: Int, bytes: Int) {
        try await storage.storage(now: now)
    }

    public func clear() async throws {
        try await storage.clear()
    }
}
