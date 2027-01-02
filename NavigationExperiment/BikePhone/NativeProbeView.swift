#if NAV7
import SwiftUI
import UIKit
import CoreGraphics
@preconcurrency import CoreLocation
import NavGeometry
import NavPlanning
import NavManeuvers

private enum NativeState: String, CaseIterable {
    case foreground = "Foreground"
    case background = "Background"
    case locked = "Protected data unavailable"
    case inactive = "Inactive"
}

private struct NativeMetrics {
    var attempts = 0
    var successes = 0
    var failures = 0
    var gaps = 0
    var lastMilliseconds = 0.0
    var maxMilliseconds = 0.0
    var totalMilliseconds = 0.0
    var mean: Double { attempts == 0 ? 0 : totalMilliseconds / Double(attempts) }

    mutating func record(success: Bool, elapsed: Double) {
        attempts += 1
        if success { successes += 1 } else { failures += 1 }
        lastMilliseconds = elapsed
        maxMilliseconds = max(maxMilliseconds, elapsed)
        totalMilliseconds += elapsed
    }
}

private struct NativeImage: @unchecked Sendable {
    let image: CGImage
}

/// Actor isolation serializes decoding, projection and drawing off the UI actor.
private actor NativePainter {
    private var map: RoadMap?
    private let tile = VectorTile(x: 2621, y: 6332)

    func render(sample: URL?, heading: Double) throws -> NativeImage {
        if map == nil {
            guard let sample else { throw CocoaError(.fileNoSuchFile) }
            let json = try VectorDecoder.geoJSON(Data(contentsOf: sample), tile: tile)
            map = try RoadMap(vectorGeoJSON: json)
        }
        guard let map else { throw CocoaError(.fileReadCorruptFile) }
        let center = try RouteCoordinate(latitude: 37.779398571318765, longitude: -122.398681640625)
        let viewport = RouteViewport(center: center, heading: heading, metersPerPixel: 1)
        let card = DashboardCard(
            maneuver: Maneuver(kind: .straight, road: nil, instruction: "Native map probe"),
            progress: RideProgress(status: .tracking, stepIndex: 0, distanceToTurn: 300,
                                   remaining: 1000, secondsRemaining: 120, speed: 0),
            arrival: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let frame = GeometryFrame(card: card, history: [], ahead: [], metersPerPixel: 1,
                                  heading: heading, turn: nil, roads: map.visible(in: viewport),
                                  areas: map.areas(in: viewport), vectorAttribution: true)
        let image = try GeometryRenderer().render(frame, theme: .dark, units: .imperial)
        guard image.width == 800, image.height == 400,
              frame.roads.contains(where: { road in
                  zip(road.points, road.points.dropFirst()).contains { a, b in
                      a.x.isFinite && a.y.isFinite && b.x.isFinite && b.y.isFinite &&
                      a != b && CGRect(x: 0, y: 84, width: 800, height: 258)
                          .intersects(CGRect(x: min(a.x, b.x), y: min(a.y, b.y),
                                             width: max(0.01, abs(a.x - b.x)),
                                             height: max(0.01, abs(a.y - b.y))))
                  }
              }), Self.containsRoadPixels(image) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return NativeImage(image: image)
    }

    // Match the dark road fills in the rendered artwork, excluding the header and footer.
    private static func containsRoadPixels(_ image: CGImage) -> Bool {
        guard let context = CGContext(data: nil, width: 800, height: 400, bitsPerComponent: 8,
                                      bytesPerRow: 3200, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue |
                                          CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: 800, height: 400))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        let fills = [(43, 57, 64), (54, 71, 79), (75, 91, 96)]
        var count = 0
        // The map lies between the header and footer in top-left artwork coordinates.
        // Restrict to the interior shared by either bitmap row orientation.
        for y in 90..<310 {
            for x in 10..<790 {
                let offset = (y * 800 + x) * 4
                let r = Int(bytes[offset]), g = Int(bytes[offset + 1]), b = Int(bytes[offset + 2])
                if fills.contains(where: { abs(r - $0.0) <= 2 && abs(g - $0.1) <= 2 && abs(b - $0.2) <= 2 }) {
                    count += 1
                    if count >= 20 { return true }
                }
            }
        }
        return false
    }
}

/// Counts delivery only. Coordinates are discarded at the delegate boundary.
@MainActor
private final class NativeLocation: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var status = "Location off"
    private let manager = CLLocationManager()
    private var active = false
    private var count = 0

    func start() {
        active = true
        count = 0
        manager.delegate = self
        authorize()
    }

    func stop() {
        active = false
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        status = "Stopped · \(count) fixes"
    }

    private func authorize() {
        guard active else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            status = "Waiting for permission"
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            manager.activityType = .otherNavigation
            manager.desiredAccuracy = kCLLocationAccuracyBest
            manager.showsBackgroundLocationIndicator = true
            manager.pausesLocationUpdatesAutomatically = false
            manager.allowsBackgroundLocationUpdates = true
            manager.startUpdatingLocation()
            status = "Waiting for fixes"
        default:
            manager.stopUpdatingLocation()
            manager.allowsBackgroundLocationUpdates = false
            status = "Location unavailable"
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in self?.authorize() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let delivered = locations.count
        Task { @MainActor [weak self] in
            guard let self, self.active else { return }
            self.count += delivered
            self.status = "\(self.count) fixes"
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, self.active else { return }
            self.status = "Location interrupted"
        }
    }
}

@MainActor
private final class NativeProbe: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var busy = false
    @Published private(set) var image: CGImage?
    @Published private(set) var metrics = Dictionary(uniqueKeysWithValues: NativeState.allCases.map { ($0, NativeMetrics()) })
    @Published private(set) var skipped = 0
    @Published private(set) var message = "Ready"
    @Published private(set) var phase: ScenePhase = .inactive
    @Published private(set) var protectedData = UIApplication.shared.isProtectedDataAvailable
    @Published private(set) var thermal = ProcessInfo.processInfo.thermalState
    @Published private(set) var peak = ProcessInfo.processInfo.thermalState
    @Published private(set) var longestGap = 0.0
    @Published private(set) var lastFailure: String?
    private let painter = NativePainter()
    private var generation = UUID()
    private var loop: Task<Void, Never>?
    private var deadline: Date?
    private let location = NativeLocation()

    var locationChanges: NativeLocation { location }

    private var state: NativeState {
        if !protectedData { return .locked }
        switch phase {
        case .active: return .foreground
        case .background: return .background
        default: return .inactive
        }
    }

    func updatePhase(_ phase: ScenePhase) {
        self.phase = phase
        if running, let deadline, Date() >= deadline { stop() }
    }

    func protectedChanged(_ available: Bool) { protectedData = available }

    func updateThermal() {
        let next = ProcessInfo.processInfo.thermalState
        if thermal != next { thermal = next }
        if running && next.rawValue > peak.rawValue { peak = next }
    }

    func start(withLocation: Bool) {
        guard !running, !busy else { return }
        generation = UUID()
        let id = generation
        metrics = Dictionary(uniqueKeysWithValues: NativeState.allCases.map { ($0, NativeMetrics()) })
        skipped = 0
        longestGap = 0
        lastFailure = nil
        peak = ProcessInfo.processInfo.thermalState
        image = nil
        running = true
        message = "Running"
        if withLocation { location.start() }
        let sample = Bundle.main.url(forResource: "sample", withExtension: "pbf")
        let deadline = Date().addingTimeInterval(180)
        self.deadline = deadline
        loop = Task { [weak self] in
            guard let self else { return }
            var heading = 0.0
            var next = ProcessInfo.processInfo.systemUptime
            var lastPublish = 0.0
            var previousSuccess: Date?
            while !Task.isCancelled, self.running, self.generation == id {
                let start = ProcessInfo.processInfo.systemUptime
                guard Date() < deadline else { self.stop(); return }
                let startedIn = self.state
                self.busy = true
                let result: Result<NativeImage, Error>
                do {
                    result = .success(try await self.painter.render(sample: sample, heading: heading))
                } catch {
                    result = .failure(error)
                }
                self.busy = false
                guard self.running, self.generation == id, !Task.isCancelled else { return }
                let end = ProcessInfo.processInfo.systemUptime
                guard Date() < deadline else { self.stop(); return }
                self.updateThermal()
                let bucket = startedIn == self.state ? startedIn : .inactive
                let elapsed = (end - start) * 1000
                switch result {
                case .success(let rendered):
                    let now = Date()
                    if let previousSuccess {
                        let gap = now.timeIntervalSince(previousSuccess)
                        if gap > self.longestGap { self.longestGap = gap }
                    }
                    previousSuccess = now
                    self.metrics[bucket]?.record(success: true, elapsed: elapsed)
                    // Limit UI image publication to once per second.
                    if end - lastPublish >= 1 || self.image == nil {
                        self.image = rendered.image
                        lastPublish = end
                    }
                    self.message = "Frame completed"
                case .failure(let error):
                    let detail = error as NSError
                    self.lastFailure = "\(bucket.rawValue) · \(detail.domain) \(detail.code)"
                    self.metrics[bucket]?.record(success: false, elapsed: elapsed)
                    self.message = "Frame unavailable"
                }
                heading = (heading + 10).truncatingRemainder(dividingBy: 360)
                next += 0.2
                if next <= end {
                    let missed = max(1, Int((end - next) / 0.2) + 1)
                    self.skipped += missed
                    self.metrics[self.state]?.gaps += missed
                    next = end + 0.2
                }
                do {
                    try await Task.sleep(nanoseconds: UInt64(max(0, next - ProcessInfo.processInfo.systemUptime) * 1_000_000_000))
                } catch { return }
            }
        }
    }

    func stop() {
        running = false
        deadline = nil
        generation = UUID()
        loop?.cancel()
        loop = nil
        location.stop()
        message = "Stopped"
        // busy remains true until an in-flight actor render returns.
    }
}

struct NativeProbeView: View {
    @Environment(\.scenePhase) private var phase
    @StateObject private var probe = NativeProbe()
    @State private var useLocation = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Native map test").font(.title2.bold())
                Text("Offline San Francisco sample · 5 frames per second")
                    .font(.subheadline).foregroundStyle(.secondary)
                if let image = probe.image {
                    Image(decorative: image, scale: 1)
                        .resizable().aspectRatio(2, contentMode: .fit)
                        .accessibilityLabel("Native map preview")
                } else {
                    Rectangle().fill(.secondary.opacity(0.15))
                        .aspectRatio(2, contentMode: .fit)
                        .overlay { Text("800 × 400") }
                }
                Toggle("Location updates while locked", isOn: $useLocation)
                    .disabled(probe.running)
                Text("For a locked test, turn this on and allow location access. The map stays on the sample area.")
                    .font(.footnote).foregroundStyle(.secondary)
                HStack {
                    Button("Start") {
                        probe.updatePhase(phase)
                        probe.start(withLocation: useLocation)
                    }.disabled(probe.running || probe.busy)
                    Button("Stop", role: .destructive) { probe.stop() }.disabled(!probe.running)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                NativeLocationStatus(location: probe.locationChanges)
                Text("Scene: \(String(describing: probe.phase))")
                Text("Protected data: \(probe.protectedData ? "available" : "unavailable")")
                Text("Thermal: \(String(describing: probe.thermal)) · Peak: \(String(describing: probe.peak))")
                Text(String(format: "Longest gap between good frames: %.2f s", probe.longestGap))
                if let failure = probe.lastFailure { Text(failure).foregroundStyle(.orange) }
                Text(probe.message)
                Text("Skipped ticks: \(probe.skipped)")
                ForEach(NativeState.allCases, id: \.self) { state in
                    if let metric = probe.metrics[state] {
                        VStack(alignment: .leading) {
                            Text(state.rawValue).font(.headline)
                            Text("Success \(metric.successes) · Failed \(metric.failures) · Gaps \(metric.gaps)")
                            Text(String(format: "Mean %.1f ms · Last %.1f ms · Max %.1f ms",
                                        metric.mean, metric.lastMilliseconds, metric.maxMilliseconds))
                                .font(.caption.monospacedDigit())
                        }
                    }
                }
                Text("Runs for up to three minutes. iOS may suspend execution when locked or in the background. Protected-data availability is an approximate lock signal. Location is counted only and never stored.")
                    .font(.footnote)
                Text("OpenFreeMap © OpenMapTiles Data from OpenStreetMap")
                    .font(.caption2)
            }.padding()
        }
        .onAppear {
            probe.updatePhase(phase)
            #if DEBUG && targetEnvironment(simulator)
            if CommandLine.arguments.contains("-previewNative") {
                useLocation = false
                probe.start(withLocation: false)
            }
            #endif
        }
        .onChange(of: phase) { _, value in probe.updatePhase(value) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            probe.protectedChanged(false)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            probe.protectedChanged(true)
        }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
            probe.updateThermal()
        }
        .onDisappear { probe.stop() }
    }
}

private struct NativeLocationStatus: View {
    @ObservedObject var location: NativeLocation
    var body: some View { Text("Location: \(location.status)") }
}
#endif
