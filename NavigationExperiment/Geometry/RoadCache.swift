import Foundation
import CryptoKit

/// Persistent cache of opaque road responses. Entries expire seven days after storage.
public actor RoadCache {
    private static let capacity = 32 * 1024 * 1024
    private static let lifetime: TimeInterval = 7 * 24 * 60 * 60
    private static let headerSize = 8 + 8 + 32
    private let directory: URL
    private let suffix: String
    private let magic: Data

    private enum CacheError: Error {
        case invalidDate
        case entryTooLarge
    }

    public init(directory: URL? = nil) {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.directory = directory ?? caches.appendingPathComponent("NavRoadCache", isDirectory: true)
        self.suffix = "roadcache"
        self.magic = Data("RDCACHE1".utf8)
    }

    internal init(directory: URL?, namespace: String, suffix: String, magic: Data) {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.directory = directory ?? caches.appendingPathComponent(namespace, isDirectory: true)
        self.suffix = suffix
        self.magic = magic
    }

    public func load(_ cell: RoadCell, now: Date = Date()) -> Data? {
        load(key: cell.id, now: now)
    }

    internal func load(key: String, now: Date) -> Data? {
        let file = location(key)
        guard let entry = readEntry(file, key: file.lastPathComponent, now: now) else {
            // Only remove files belonging to this cache.
            if isCacheFile(file) { try? FileManager.default.removeItem(at: file) }
            return nil
        }
        return entry
    }

    public func store(_ data: Data, for cell: RoadCell, now: Date = Date()) throws {
        try store(data, key: cell.id, now: now)
    }

    internal func store(_ data: Data, key: String, now: Date) throws {
        let timestamp = now.timeIntervalSinceReferenceDate
        guard timestamp.isFinite else { throw CacheError.invalidDate }
        guard data.count <= Self.capacity - Self.headerSize else { throw CacheError.entryTooLarge }
        try prepareDirectory()
        let file = location(key)
        var bits = timestamp.bitPattern.bigEndian
        let dateBytes = withUnsafeBytes(of: &bits) { Data($0) }
        let digest = checksum(key: file.lastPathComponent, date: dateBytes, data: data)
        var entry = magic
        entry.append(dateBytes)
        entry.append(digest)
        entry.append(data)
        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        try entry.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try entry.write(to: file, options: .atomic)
        #endif
        try trim(now: now, keeping: file)
    }

    /// Count valid files in this namespace only, including their integrity headers.
    func storage(now: Date) throws -> (count: Int, bytes: Int) {
        var count = 0
        var bytes = 0
        for file in try cacheFiles() {
            try Task.checkCancellation()
            guard let data = readEntry(file, key: file.lastPathComponent, now: now) else { continue }
            bytes += data.count + Self.headerSize
            count += 1
        }
        return (count, bytes)
    }

    public func clear() throws {
        for file in try cacheFiles() {
            try FileManager.default.removeItem(at: file)
        }
    }

    private func location(_ key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(name + "." + suffix, isDirectory: false)
    }

    private func prepareDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    private func cacheFiles() throws -> [URL] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            .filter { file in
                let stem = file.deletingPathExtension().lastPathComponent
                return isCacheFile(file) && file.pathExtension == suffix && stem.utf8.count == 64 &&
                    stem.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
            }
    }

    private func isCacheFile(_ file: URL) -> Bool {
        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else {
            return false
        }
        return values.isRegularFile == true || values.isSymbolicLink == true
    }

    private func size(_ file: URL) -> Int? {
        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, (Self.headerSize...Self.capacity).contains(size) else { return nil }
        return size
    }

    private func date(from bytes: Data, now: Date) -> TimeInterval? {
        guard bytes.count == 16, bytes.prefix(8) == magic else { return nil }
        let bits = bytes.dropFirst(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        let timestamp = Double(bitPattern: bits)
        let age = now.timeIntervalSinceReferenceDate - timestamp
        guard timestamp.isFinite, age.isFinite, age >= 0, age < Self.lifetime else { return nil }
        return timestamp
    }

    private func checksum(key: String, date: Data, data: Data) -> Data {
        var hash = SHA256()
        hash.update(data: Data(key.utf8))
        hash.update(data: date)
        hash.update(data: data)
        return Data(hash.finalize())
    }

    private func readEntry(_ file: URL, key: String, now: Date) -> Data? {
        guard let expected = size(file), let bytes = try? Data(contentsOf: file),
              bytes.count == expected, date(from: Data(bytes.prefix(16)), now: now) != nil else { return nil }
        let dateBytes = Data(bytes[8..<16])
        let storedDigest = Data(bytes[16..<Self.headerSize])
        let payload = Data(bytes.dropFirst(Self.headerSize))
        guard checksum(key: key, date: dateBytes, data: payload) == storedDigest else { return nil }
        return payload
    }

    private func trim(now: Date, keeping: URL) throws {
        var entries: [(file: URL, size: Int, date: TimeInterval)] = []
        for file in try cacheFiles() {
            guard let bytes = size(file),
                  let handle = try? FileHandle(forReadingFrom: file) else {
                try FileManager.default.removeItem(at: file)
                continue
            }
            let prefix = try? handle.read(upToCount: 16)
            try? handle.close()
            guard let prefix, let timestamp = date(from: prefix, now: now) else {
                try FileManager.default.removeItem(at: file)
                continue
            }
            entries.append((file, bytes, timestamp))
        }
        var total = entries.reduce(0) { $0 + $1.size }
        // Evict oldest writes first. Keep the new entry on timestamp ties.
        entries.sort {
            if $0.date != $1.date { return $0.date < $1.date }
            if ($0.file == keeping) != ($1.file == keeping) { return $1.file == keeping }
            return $0.file.lastPathComponent < $1.file.lastPathComponent
        }
        for entry in entries where total > Self.capacity {
            try FileManager.default.removeItem(at: entry.file)
            total -= entry.size
        }
    }
}
