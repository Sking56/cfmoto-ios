import Foundation
import CoreLocation
import MapLibre
import SwiftUI
import UIKit

enum ProbeBucket: String, CaseIterable {
    case foreground = "Foreground"
    case background = "Background"
    case locked = "Protected data unavailable"
    case inactive = "Inactive"
}

struct SnapshotMetrics {
    var successes = 0
    var failures = 0
    var totalMilliseconds = 0.0
    var lastMilliseconds = 0.0
    var maxMilliseconds = 0.0

    mutating func record(success: Bool, milliseconds: Double) {
        if success { successes += 1 } else { failures += 1 }
        totalMilliseconds += milliseconds
        lastMilliseconds = milliseconds
        maxMilliseconds = max(maxMilliseconds, milliseconds)
    }

    var meanMilliseconds: Double {
        let count = successes + failures
        return count == 0 ? 0 : totalMilliseconds / Double(count)
    }
}

@MainActor
final class SnapshotProbe: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var image: UIImage?
    @Published private(set) var metrics = Dictionary(uniqueKeysWithValues: ProbeBucket.allCases.map { ($0, SnapshotMetrics()) })
    @Published private(set) var skipped = 0
    @Published private(set) var message = "Ready"
    @Published private(set) var phase: ScenePhase = .inactive
    @Published private(set) var protectedDataAvailable = UIApplication.shared.isProtectedDataAvailable

    /// Called on the main actor for each successful snapshot.
    var onSnapshot: ((UIImage) -> Void)?

    private var loop: Task<Void, Never>?
    private var snapshotter: MLNMapSnapshotter?
    private var styleURL: URL?
    private var generation = UUID()

    func updatePhase(_ phase: ScenePhase) {
        self.phase = phase
        protectedDataAvailable = UIApplication.shared.isProtectedDataAvailable
    }

    func protectedDataChanged(available: Bool) {
        protectedDataAvailable = available
    }

    private var bucket: ProbeBucket {
        if !protectedDataAvailable { return .locked }
        switch phase {
        case .active: return .foreground
        case .background: return .background
        default: return .inactive
        }
    }

    @discardableResult
    func start() -> Bool {
        guard !running else { return true }
        do {
            styleURL = try Self.makeLocalStyle()
        } catch {
            message = "Local style setup failed: \(error.localizedDescription)"
            return false
        }
        generation = UUID()
        metrics = Dictionary(uniqueKeysWithValues: ProbeBucket.allCases.map { ($0, SnapshotMetrics()) })
        skipped = 0
        image = nil
        running = true
        message = "Running"
        let deadline = Date().addingTimeInterval(180)
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.running else { return }
                guard Date() < deadline else { self.stop(); return }
                self.tick()
                do { try await Task.sleep(nanoseconds: 1_000_000_000) }
                catch { return }
            }
        }
        return true
    }

    func stop() {
        running = false
        generation = UUID()
        loop?.cancel()
        loop = nil
        snapshotter?.cancel()
        snapshotter = nil
        if let styleURL {
            try? FileManager.default.removeItem(at: styleURL.deletingLastPathComponent())
        }
        styleURL = nil
        message = "Stopped"
    }

    private func tick() {
        guard let styleURL else { return }
        guard snapshotter == nil else {
            skipped += 1
            return
        }
        let startedIn = bucket
        let heading = Double(metrics.values.reduce(0) { $0 + $1.successes + $1.failures } % 36) * 10
        let camera = MLNMapCamera(
            lookingAtCenter: CLLocationCoordinate2D(latitude: 37.779398571318765, longitude: -122.398681640625),
            altitude: 1050, pitch: 0, heading: heading
        )
        let options = MLNMapSnapshotOptions(styleURL: styleURL, camera: camera, size: CGSize(width: 800, height: 400))
        options.zoomLevel = 16
        options.scale = 1
        let renderer = MLNMapSnapshotter(options: options)
        snapshotter = renderer
        let id = generation
        let start = ProcessInfo.processInfo.systemUptime
        renderer.start { [weak self] snapshot, error in
            Task { @MainActor in
                guard let self, self.running, self.generation == id else { return }
                self.snapshotter = nil
                let milliseconds = (ProcessInfo.processInfo.systemUptime - start) * 1000
                let image = snapshot?.image
                let success = error == nil && Self.containsStreets(image?.cgImage)
                let bucket = self.bucket == startedIn ? startedIn : .inactive
                self.metrics[bucket]?.record(success: success, milliseconds: milliseconds)
                if let image, success {
                    self.image = image
                    self.onSnapshot?(image)
                    self.message = "Snapshot completed"
                } else {
                    self.message = error?.localizedDescription ?? "Missing streets or incorrect image dimensions"
                }
            }
        }
    }

    // Ignore the attribution border. A valid image must contain actual street
    // colors in the interior, even if the SDK reports a successful snapshot.
    private static func containsStreets(_ image: CGImage?) -> Bool {
        guard let image, image.width == 800, image.height == 400,
              let context = CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8,
                                      bytesPerRow: 1600, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: 400, height: 200))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        var count = 0
        for y in 20..<180 {
            for x in 20..<380 {
                let i = (400 * y + x) * 4
                if bytes[i] > 50 && bytes[i + 1] > 65 && bytes[i + 2] > 65 {
                    count += 1
                    if count >= 100 { return true }
                }
            }
        }
        return false
    }

    private static func makeLocalStyle() throws -> URL {
        guard let sample = Bundle.main.url(forResource: "sample", withExtension: "geojson") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let data = try Data(contentsOf: sample)
        guard let geoJSON = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              geoJSON["type"] as? String == "FeatureCollection" else {
            throw CocoaError(.fileReadCorruptFile)
        }
        // Inline GeoJSON and simple line layers require no tiles, fonts or sprites.
        let style: [String: Any] = [
            "version": 8,
            "sources": ["roads": ["type": "geojson", "data": geoJSON]],
            "layers": [
                ["id": "background", "type": "background", "paint": ["background-color": "#14252e"]],
                ["id": "minor", "type": "line", "source": "roads",
                 "filter": ["==", "class", "minor"],
                 "paint": ["line-color": "#445965", "line-width": 1]],
                ["id": "local", "type": "line", "source": "roads",
                 "filter": ["==", "class", "local"],
                 "paint": ["line-color": "#66808a", "line-width": 2]],
                ["id": "major", "type": "line", "source": "roads",
                 "filter": ["==", "class", "major"],
                 "paint": ["line-color": "#e1bb72", "line-width": 4]]
            ]
        ]
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("style.json")
        try JSONSerialization.data(withJSONObject: style).write(to: url, options: .atomic)
        return url
    }
}
