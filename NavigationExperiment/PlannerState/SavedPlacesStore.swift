import Foundation
import NavPlanning

/// Only explicitly saved destinations and opted-in selections are serialized.
struct PlacesSnapshot: Codable {
    struct Place: Codable {
        let name: String
        let subtitle: String?
        let latitude: Double
        let longitude: Double

        init(_ destination: Destination) {
            name = destination.name
            subtitle = destination.subtitle
            latitude = destination.coordinate.latitude
            longitude = destination.coordinate.longitude
        }

        var destination: Destination? {
            guard name.utf8.count <= 512, (subtitle?.utf8.count ?? 0) <= 1024,
                  let coordinate = try? RouteCoordinate(latitude: latitude, longitude: longitude) else { return nil }
            return try? Destination(name: name, subtitle: subtitle, coordinate: coordinate)
        }
    }

    var saved: [Place] = []
    var home: Place?
    var work: Place?
    var recent: [Place] = []
    var rememberRecents = false
    var avoidances = RouteAvoidances()
}

struct SavedPlacesStore {
    let directory: URL

    init(directory: URL? = nil) {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.directory = directory ?? base.appendingPathComponent("NavSavedPlaces", isDirectory: true)
    }

    private var file: URL { directory.appendingPathComponent("places.json") }

    func load() -> PlacesSnapshot {
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= 256 * 1024, let data = try? Data(contentsOf: file),
              let snapshot = try? JSONDecoder().decode(PlacesSnapshot.self, from: data) else {
            return PlacesSnapshot()
        }
        return snapshot
    }

    func save(_ snapshot: PlacesSnapshot) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        let data = try JSONEncoder().encode(snapshot)
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: file, options: .atomic)
        #endif
    }
}
