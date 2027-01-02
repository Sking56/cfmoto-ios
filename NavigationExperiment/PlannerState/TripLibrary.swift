import Foundation
import NavPlanning
import Observation

public struct SavedTrip: Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let stops: [Destination]
}

/// Stores only trips explicitly saved by the rider.
@available(macOS 14, *)
@MainActor @Observable public final class TripLibrary {
    public private(set) var trips: [SavedTrip] = []
    public var issue: String?

    @ObservationIgnored private let directory: URL
    private static let maxTrips = 12
    private static let maxBytes = 256 * 1024

    private struct Record: Codable {
        let id: UUID
        let name: String
        let stops: [PlacesSnapshot.Place]
    }

    private struct Snapshot: Codable {
        let trips: [Record]
    }

    private enum StoreError: Error {
        case invalid
    }

    public init(directory: URL? = nil) {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.directory = directory ?? base.appendingPathComponent("NavSavedTrips", isDirectory: true)
        do {
            trips = try read()
        } catch {
            issue = "Could not read saved trips. Existing data has been left intact."
        }
    }

    private var file: URL { directory.appendingPathComponent("trips.json") }

    private static func validName(_ name: String) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            name.utf8.count <= 256 && name.count <= 80 &&
            !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
    }

    private static func validStops(_ stops: [Destination]) -> Bool {
        (1...8).contains(stops.count) &&
            stops.allSatisfy { PlacesSnapshot.Place($0).destination != nil } &&
            zip(stops, stops.dropFirst()).allSatisfy { $0.coordinate != $1.coordinate }
    }

    private func read() throws -> [SavedTrip] {
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: file)
        } catch {
            // FileHandle can report NSFileNoSuchFileError for a new library.
            // Permission failures and damaged files must never become empty saves.
            let reason = error as NSError
            guard reason.domain == NSCocoaErrorDomain,
                  [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(reason.code) else { throw error }
            return []
        }
        defer { try? handle.close() }
        let data = try handle.read(upToCount: Self.maxBytes + 1) ?? Data()
        guard data.count <= Self.maxBytes else { throw StoreError.invalid }
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
        guard snapshot.trips.count <= Self.maxTrips,
              Set(snapshot.trips.map(\.id)).count == snapshot.trips.count else { throw StoreError.invalid }
        return try snapshot.trips.map { record in
            guard Self.validName(record.name) else { throw StoreError.invalid }
            let stops = record.stops.compactMap(\.destination)
            guard stops.count == record.stops.count, Self.validStops(stops) else { throw StoreError.invalid }
            return SavedTrip(id: record.id, name: record.name, stops: stops)
        }
    }

    private func write(_ trips: [SavedTrip]) throws {
        let snapshot = Snapshot(trips: trips.map {
            Record(id: $0.id, name: $0.name, stops: $0.stops.map(PlacesSnapshot.Place.init))
        })
        let data = try JSONEncoder().encode(snapshot)
        guard data.count <= Self.maxBytes else { throw StoreError.invalid }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: file, options: .atomic)
        #endif
    }

    @discardableResult public func save(name: String, stops: [Destination]) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.validName(name) else {
            issue = "Enter a trip name of up to 80 characters."
            return false
        }
        guard Self.validStops(stops) else {
            issue = "Choose 1–8 valid stops with no consecutive duplicates."
            return false
        }
        do {
            var current = try read()
            guard current.count < Self.maxTrips else {
                trips = current
                issue = "You can save up to 12 trips."
                return false
            }
            current.append(SavedTrip(id: UUID(), name: name, stops: stops))
            try write(current)
            trips = current
            issue = nil
            return true
        } catch {
            issue = "Could not save trips. Existing data has been left intact."
            return false
        }
    }

    @discardableResult public func delete(id: UUID) -> Bool {
        do {
            var current = try read()
            guard let index = current.firstIndex(where: { $0.id == id }) else {
                trips = current
                issue = "Trip not found."
                return false
            }
            current.remove(at: index)
            try write(current)
            trips = current
            issue = nil
            return true
        } catch {
            issue = "Could not delete the trip. Existing data has been left intact."
            return false
        }
    }
}
