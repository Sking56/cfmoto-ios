import Foundation
import NavPlanning

public struct LiveMapResult: Sendable {
    public let downloaded: Int
    public let cached: Int
    public let unavailable: Bool
    public let limited: Bool
    public let retryAfter: TimeInterval?
}

/// A ride-scoped, serial, cache-first neighborhood downloader.
public actor LiveMapLoader {
    private let provider: any VectorProviding
    private let cache: VectorCache
    private var budget: RollingMapBudget?
    private let uptime: @Sendable () -> TimeInterval
    private var busy = false
    private var requests = 0
    private var responseBytes = 0
    private var metadataCharged = false
    private static let requestLimit = 32
    private static let byteLimit = 36 * 1024 * 1024
    private static let tileLimit = 4 * 1024 * 1024
    private static let metadataLimit = 1024 * 1024

    public init(provider: any VectorProviding = OpenFreeMapProvider(), cache: VectorCache = VectorCache(),
                budget: RollingMapBudget? = nil,
                uptime: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.budget = budget
        self.uptime = uptime
        self.provider = provider
        self.cache = cache
    }

    /// Counts describe this call. Failed requests stop this fill; later fills
    /// may retry within the remaining ride budget.
    public func fill(near coordinate: RouteCoordinate, tiles: [VectorTile]? = nil,
                     progress: @Sendable (_ first: Bool) async -> Void = { _ in }) async throws -> LiveMapResult {
        // Actor reentrancy must not permit overlapping fetches or budget reservations.
        while busy {
            try await Task.sleep(for: .milliseconds(50))
        }
        try Task.checkCancellation()
        busy = true
        defer { busy = false }
        guard let center = VectorTile(coordinate: coordinate) else {
            return LiveMapResult(downloaded: 0, cached: 0, unavailable: true, limited: false, retryAfter: nil)
        }
        var downloaded = 0
        var cached = 0
        var unavailable = false
        var limited = false
        var retryAfter: TimeInterval?
        var missing: [VectorTile] = []

        // Check the entire neighborhood on disk before authorizing any transfer.
        var seen: Set<VectorTile> = []
        let plan = ([center] + (tiles ?? center.neighbors).prefix(13)).filter {
            (0..<16384).contains($0.x) && (0..<16384).contains($0.y) && seen.insert($0).inserted
        }
        for tile in plan.prefix(13) {
            try Task.checkCancellation()
            let data = await cache.load(tile)
            try Task.checkCancellation()
            if let data, (try? VectorDecoder.geoJSON(data, tile: tile)) != nil {
                cached += 1
            } else {
                missing.append(tile)
            }
        }

        for tile in missing {
            try Task.checkCancellation()
            // Reserve the provider's maximum body and metadata sizes before
            // fetching. Failed transfers retain their reservation.
            let metadata = metadataCharged && budget == nil ? 0 : Self.metadataLimit
            let reservation = Self.tileLimit + metadata
            if budget != nil {
                let now = uptime()
                guard budget?.reserve(bytes: reservation, at: now) == true else {
                    limited = true
                    retryAfter = budget?.delay(for: reservation, at: now)
                    break
                }
            } else {
                // Preserve the original NAV-9 session caps.
                guard requests < Self.requestLimit, reservation <= Self.byteLimit - responseBytes else {
                    limited = true
                    break
                }
                requests += 1
                responseBytes += reservation
            }
            var settled = false
            do {
                let data = try await provider.fetch(tile)
                try Task.checkCancellation()
                guard data.count <= Self.tileLimit else {
                    unavailable = true
                    break
                }
                let unused = Self.tileLimit - data.count
                if budget != nil {
                    let charge = await (provider as? OpenFreeMapProvider)?.responseCharge ?? data.count
                    budget?.refund(bytes: reservation - charge)
                    settled = true
                } else { responseBytes -= unused }
                metadataCharged = true
                _ = try VectorDecoder.geoJSON(data, tile: tile)
                try await cache.store(data, for: tile)
                try Task.checkCancellation()
                downloaded += 1
                await progress(downloaded == 1)
                try Task.checkCancellation()
            } catch {
                // Offline connection failures must not consume a whole tile allowance.
                // Unknown providers retain their reservation on failure.
                if !settled, budget != nil, let provider = provider as? OpenFreeMapProvider {
                    let charge = await provider.responseCharge
                    budget?.refund(bytes: reservation - charge)
                }
                // Cancellation may also have discarded the metadata template.
                metadataCharged = false
                try Task.checkCancellation()
                unavailable = true
                break
            }
        }
        return LiveMapResult(downloaded: downloaded, cached: cached, unavailable: unavailable, limited: limited, retryAfter: retryAfter)
    }
}
