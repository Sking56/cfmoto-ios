import Foundation
import zlib

public struct VectorTile: Hashable, Sendable {
    public let x: Int
    public let y: Int

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }
}

public protocol VectorProviding: Sendable {
    func fetch(_ tile: VectorTile) async throws -> Data
}

/// Bounded XYZ tile provider for explicit preparations and opt-in live fills.
/// Offline route replacements use the cache without calling this provider.
public actor OpenFreeMapProvider: VectorProviding {
    private static let root = "https://tiles.openfreemap.org/planet"
    private static let limit = 4 * 1024 * 1024
    private var template: String?
    // A live loader owns one provider and serializes all of its requests.
    private(set) var responseCharge = 0
    private let onTileTransfer: (@Sendable (Bool) -> Void)?

    public init(onTileTransfer: (@Sendable (Bool) -> Void)? = nil) {
        self.onTileTransfer = onTileTransfer
    }

    public func fetch(_ tile: VectorTile) async throws -> Data {
        responseCharge = 0
        guard (0..<16384).contains(tile.x), (0..<16384).contains(tile.y) else {
            throw URLError(.badURL)
        }
        try Task.checkCancellation()
        if template == nil {
            let metadata = try await response(Self.root, limit: 1_048_576).0
            template = try Self.readTemplate(metadata)
        }
        guard let template else { throw URLError(.cannotParseResponse) }
        let url = template.replacingOccurrences(of: "{z}/{x}/{y}", with: "14/\(tile.x)/\(tile.y)")
        try Task.checkCancellation()
        do {
            let (data, cellular) = try await response(url, limit: Self.limit)
            try Task.checkCancellation()
            let tile = try Self.unpack(data)
            onTileTransfer?(cellular)
            return tile
        } catch {
            self.template = nil
            throw error
        }
    }

    private func response(_ url: String, limit: Int) async throws -> (Data, Bool) {
        let response = BoundedMapResponse(limit: limit, live: onTileTransfer != nil)
        defer { responseCharge += response.receivedBytes }
        return try await response.loadMeasured(request(url))
    }

    static func readTemplate(_ data: Data) throws -> String {
        struct Metadata: Decodable { let tiles: [String]; let scheme: String? }
        let info = try JSONDecoder().decode(Metadata.self, from: data)
        let suffix = "/{z}/{x}/{y}.pbf"
        guard info.scheme == nil || info.scheme == "xyz", let url = info.tiles.first,
              url.hasPrefix(root + "/"), url.hasSuffix(suffix), url.utf8.count < 256 else {
            throw URLError(.badURL)
        }
        let version = url.dropFirst(root.count + 1).dropLast(suffix.count)
        guard !version.isEmpty, version.utf8.allSatisfy({
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 95 || $0 == 45
        }) else { throw URLError(.badURL) }
        return url
    }

    private func request(_ address: String) throws -> URLRequest {
        var request = try Self.request(address)
        if onTileTransfer != nil {
            request.allowsCellularAccess = true
            request.allowsConstrainedNetworkAccess = false
        }
        return request
    }

    private static func request(_ address: String) throws -> URLRequest {
        guard let url = URL(string: address), url.scheme == "https", url.host == "tiles.openfreemap.org"
        else { throw URLError(.badURL) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("OpenCFMoto-Nav7/0.1 (+https://github.com/Sking56/cfmoto-ios)", forHTTPHeaderField: "User-Agent")
        return request
    }

    // URLSession normally decodes Content-Encoding. Some vector endpoints
    // instead serve a gzip file as the payload. Bound both forms.
    static func unpack(_ data: Data) throws -> Data {
        guard !data.isEmpty, data.count <= limit else { throw URLError(.dataLengthExceedsMaximum) }
        guard data.starts(with: [0x1f, 0x8b]) else { return data }
        var stream = z_stream()
        guard inflateInit2_(&stream, 31, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw URLError(.cannotDecodeContentData)
        }
        defer { inflateEnd(&stream) }
        var result = Data(count: limit)
        let status = data.withUnsafeBytes { (source: UnsafeRawBufferPointer) in
            result.withUnsafeMutableBytes { (target: UnsafeMutableRawBufferPointer) in
                stream.next_in = UnsafeMutablePointer(mutating: source.bindMemory(to: Bytef.self).baseAddress)
                stream.avail_in = uInt(source.count)
                stream.next_out = target.bindMemory(to: Bytef.self).baseAddress
                stream.avail_out = uInt(target.count)
                return inflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END, stream.avail_in == 0, stream.total_out > 0 else {
            throw URLError(.cannotDecodeContentData)
        }
        result.count = Int(stream.total_out)
        return result
    }
}
