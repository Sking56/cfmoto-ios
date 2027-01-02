#if NAV8
import Foundation
import NavGeometry
import NavPlanning
import SwiftUI

/// Owns only automatic vector coverage. Imported maps remain owned by the planner.
@MainActor @Observable
final class StreetCoverage {
    private(set) var map: RoadMap?
    private(set) var busy = false
    private(set) var enabled = false
    private(set) var outsideCoverage = false
    private(set) var windowLoads = 0
    private(set) var windowMisses = 0
    private(set) var ready = 0
    private(set) var cached = 0
    private(set) var total = 0
    private(set) var limited = false
    private(set) var storageCount = 0
    private(set) var storageBytes = 0
    private(set) var message = "Route guidance only"
    private(set) var retryDownload = false
    private(set) var clearing = false

    @ObservationIgnored private let loader = VectorLoader()
    @ObservationIgnored private var preparation: Task<Void, Never>?
    @ObservationIgnored private var followTask: Task<Void, Never>?
    @ObservationIgnored private var storageTask: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var followGeneration = UUID()
    @ObservationIgnored private var lastTile: VectorTile?
    @ObservationIgnored private var latest: RouteCoordinate?
    @ObservationIgnored private weak var followingRide: BikeRideModel?
    @ObservationIgnored private var paused = false

    func prepare(_ route: RouteModel, download: Bool, ride: BikeRideModel) {
        // Network preparation is an explicit pre-ride action only.
        guard !clearing, !download || !ride.busy else { return }
        let position = ride.busy ? latest : nil
        cancel()
        if let position {
            latest = position
            followingRide = ride
        }
        let id = generation
        enabled = true
        outsideCoverage = false
        retryDownload = download
        paused = false
        if !ride.busy { map = nil }
        ready = 0
        cached = 0
        total = 0
        limited = false
        busy = true
        message = "Checking saved areas…"
        preparation = Task { [weak self, loader, weak ride] in
            defer {
                if let self, self.generation == id {
                    self.busy = false
                    self.preparation = nil
                    self.refreshStorage()
                    self.catchUp()
                }
            }
            do {
                let result = try await loader.prepare(route, online: download, expanded: true) { [weak self, weak ride] update in
                    await self?.publish(update, id: id, ride: ride)
                }
                guard let self, self.generation == id, !Task.isCancelled else { return }
                self.publish(result, id: id, ride: ride)
                if result.total == 0 {
                    self.message = "No planned areas available. Route guidance continues."
                } else if result.ready == result.total && !result.limited {
                    self.retryDownload = false
                    self.message = "Ready · \(result.ready) of \(result.total) areas saved"
                } else {
                    self.message = "Partial · \(result.ready)/\(result.total) areas ready"
                    if result.limited {
                        self.message += result.ready < result.total ? " · Some areas unavailable" : " · First part of route only"
                        if result.ready == result.total { self.retryDownload = false }
                    }
                }
            } catch {
                if self?.generation == id { self?.message = "Preparation stopped. Saved areas remain available." }
            }
        }
    }

    private func publish(_ update: RoadCoverage, id: UUID, ride: BikeRideModel?) {
        guard generation == id, !Task.isCancelled else { return }
        ready = update.ready
        cached = update.cached
        total = update.total
        limited = update.limited
        // During a ride the current GPS window owns the display. Updating it
        // for every tile in a reroute would evict and redraw unchanged artwork.
        if ride?.busy != true, let layer = update.map {
            // A user-imported layer has no vector attribution. Never replace it
            // with automatically prepared coverage.
            if let ride, let existing = ride.roadMap, !existing.vectorAttribution { return }
            map = layer
        }
        message = "Preparing map · \(cached) of \(total) areas saved"
    }

    /// Reroutes may read saved tiles only. They never authorize a download.
    func extend(_ route: RouteModel, ride: BikeRideModel) {
        guard enabled, !clearing else { return }
        prepare(route, download: false, ride: ride)
    }

    /// Called with usable GPS fixes. Only the latest tile window may be installed.
    func follow(_ coordinate: RouteCoordinate, ride: BikeRideModel) {
        guard enabled, !paused, !clearing,
              ride.roadMap?.vectorAttribution != false,
              let tile = VectorTile(coordinate: coordinate) else { return }
        latest = coordinate
        followingRide = ride
        guard !busy else { return }
        if tile == lastTile { return }
        lastTile = tile
        followTask?.cancel()
        let id = UUID()
        followGeneration = id
        followTask = Task { [weak self, weak ride, loader] in
            do {
                try await Task.sleep(nanoseconds: 250_000_000)
                try Task.checkCancellation()
                // window reads the cache only and searches adjacent saved tiles.
                let layer = try await loader.window(near: coordinate)
                guard let self, self.followGeneration == id, self.enabled,
                      !self.paused, !self.busy, !Task.isCancelled,
                      let ride, ride.busy else { return }
                guard ride.roadMap?.vectorAttribution != false else { return }
                // Install and count only the current ride's completed window.
                self.outsideCoverage = layer == nil
                self.map = layer
                ride.install(layer)
                self.windowLoads += 1
                if layer == nil { self.windowMisses += 1 }
                self.followTask = nil
            } catch {
                guard let self, self.followGeneration == id else { return }
                self.lastTile = nil
                self.followTask = nil
            }
        }
    }

    private func catchUp() {
        lastTile = nil
        if let latest, let ride = followingRide, ride.busy {
            follow(latest, ride: ride)
        }
    }

    func cancel() {
        guard !clearing else { return }
        generation = UUID()
        preparation?.cancel()
        preparation = nil
        followGeneration = UUID()
        followTask?.cancel()
        followTask = nil
        lastTile = nil
        latest = nil
        followingRide = nil
        paused = true
        outsideCoverage = false
        if busy { message = "Stopped. Saved areas remain available." }
        busy = false
    }

    /// Stop network preparation while keeping saved-tile following available.
    func stopPreparing() {
        guard busy, !clearing else { return }
        generation = UUID()
        preparation?.cancel()
        preparation = nil
        busy = false
        paused = false
        message = "Preparation stopped. Saved areas remain available."
        refreshStorage()
        catchUp()
    }

    /// Cancel any download before projection begins. Keep the prepared map.
    func resumeForRide() {
        guard !clearing else { return }
        cancel()
        windowLoads = 0
        windowMisses = 0
        paused = !enabled
        if enabled { message = "Using saved areas during projection." }
        refreshStorage()
    }

    func disable() {
        guard !clearing else { return }
        cancel()
        enabled = false
        map = nil
        latest = nil
        followingRide = nil
        retryDownload = false
        message = "Route guidance only"
    }

    func refreshStorage() {
        guard !clearing else { return }
        storageTask?.cancel()
        storageTask = Task { [weak self, loader] in
            do {
                let usage = try await loader.storage()
                guard !Task.isCancelled else { return }
                self?.storageCount = usage.count
                self?.storageBytes = usage.bytes
            } catch { }
        }
    }

    func clear() {
        guard !clearing else { return }
        disable()
        storageTask?.cancel()
        clearing = true
        busy = true
        message = "Removing saved areas…"
        Task { [weak self, loader] in
            do {
                try await loader.clear()
                self?.storageCount = 0
                self?.storageBytes = 0
                self?.message = "Saved areas removed."
            } catch {
                self?.message = "Could not remove saved areas."
            }
            self?.clearing = false
            self?.busy = false
            self?.refreshStorage()
        }
    }
}

struct StreetControls: View {
    let route: RouteModel
    let ride: BikeRideModel
    let streets: StreetCoverage
    @State private var clearing = false

    var body: some View {
        Section {
            Label(streets.message, systemImage: streets.busy ? "arrow.triangle.2.circlepath" :
                (!streets.enabled ? "point.topleft.down.to.point.bottomright.curvepath" :
                    streets.ready == streets.total && streets.total > 0 && !streets.limited ? "checkmark.circle.fill" : "map"))
                .font(.subheadline.weight(.medium))
            if streets.busy {
                if streets.total > 0 && !streets.clearing {
                    ProgressView(value: Double(streets.ready), total: Double(streets.total))
                } else {
                    ProgressView()
                }
                if !streets.clearing {
                    Button("Stop preparing") { streets.stopPreparing() }
                }
            } else {
                Button(streets.retryDownload ? "Retry download" : "Download route map", systemImage: "arrow.down.circle") {
                    streets.prepare(route, download: true, ride: ride)
                }
                Button("Use saved areas only", systemImage: "internaldrive") {
                    streets.prepare(route, download: false, ride: ride)
                }
                if streets.enabled {
                    Button("Turn off automatic maps") { streets.disable() }
                }
                if streets.storageCount > 0 {
                    Button("Remove saved areas", role: .destructive) { clearing = true }
                }
            }
            if streets.storageCount > 0 {
                LabeledContent("Saved areas", value: "\(streets.storageCount) · \(ByteCountFormatter.string(fromByteCount: Int64(streets.storageBytes), countStyle: .file))")
                    .font(.footnote)
            }
        } header: {
            Text("Offline map")
        } footer: {
            Text("Downloads share up to 32 approximate areas with OpenFreeMap. Saved maps last up to 7 days. Reroutes use saved areas only.")
            Text("[OpenFreeMap](https://openfreemap.org/) © [OpenMapTiles](https://openmaptiles.org/) Data from [OpenStreetMap](https://www.openstreetmap.org/copyright)")
        }
        .task { streets.refreshStorage() }
        .confirmationDialog("Remove all saved map areas?", isPresented: $clearing) {
            Button("Remove saved areas", role: .destructive) { streets.clear() }
        }
    }
}
#elseif NAV6
import Foundation
import NavGeometry
import NavPlanning
import SwiftUI

@MainActor @Observable
final class StreetCoverage {
    private(set) var map: RoadMap?
    private(set) var busy = false
    private(set) var enabled = false
    private(set) var message = "Use saved areas or download streets before joining bike Wi-Fi."
    #if NAV7
    @ObservationIgnored private let loader = VectorLoader()
    private static let unavailable = "No map coverage. Route guidance remains available."
    #else
    @ObservationIgnored private let loader = RoadLoader()
    private static let unavailable = "Outside US coverage. Route guidance remains available."
    #endif
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var online = false

    func prepare(_ route: RouteModel, download: Bool, ride: BikeRideModel) {
        cancel()
        if !ride.busy { map = nil }
        enabled = true
        online = download
        busy = true
        message = "Checking saved streets…"
        let id = generation
        task = Task { [weak self, loader, weak ride] in
            defer { if self?.generation == id { self?.busy = false } }
            do {
                let result = try await loader.prepare(route, online: download) { [weak self, weak ride] update in
                    await self?.publish(update, id: id, ride: ride)
                }
                guard let self, self.generation == id else { return }
                if result.total == 0 {
                    self.message = Self.unavailable
                } else if result.ready == 0 {
                    self.message = download ? "No new streets available. Route guidance continues." : "No saved streets for this route."
                } else {
                    self.message = "\(result.ready) of \(result.total) areas ready · \(result.cached) saved"
                    if result.limited { self.message += " · First part of route only" }
                }
            } catch {
                if self?.generation == id { self?.message = "Street download stopped." }
            }
        }
    }

    private func publish(_ update: RoadCoverage, id: UUID, ride: BikeRideModel?) {
        guard id == generation else { return }
        if let map = update.map {
            self.map = map
            ride?.install(map)
        }
        message = "Preparing streets · \(update.ready)/\(update.total) areas"
    }

    func extend(_ route: RouteModel, ride: BikeRideModel) {
        guard enabled else { return }
        #if NAV7
        // Never initiate another provider download during a ride.
        prepare(route, download: false, ride: ride)
        #else
        prepare(route, download: online, ride: ride)
        #endif
    }

    func cancel() {
        generation = UUID()
        task?.cancel()
        task = nil
        if busy { message = "Stopped. Prepared areas remain available." }
        busy = false
    }

    func disable() {
        cancel()
        enabled = false
        online = false
        map = nil
        message = "Automatic streets off."
    }

    func clear() {
        disable()
        let id = generation
        busy = true
        message = "Clearing saved streets…"
        task = Task { [weak self, loader] in
            do {
                try await loader.clear()
                guard self?.generation == id else { return }
                self?.message = "Saved streets cleared."
            } catch {
                if self?.generation == id { self?.message = "Could not clear saved streets." }
            }
            if self?.generation == id { self?.busy = false }
        }
    }
}

struct StreetControls: View {
    let route: RouteModel
    let ride: BikeRideModel
    let streets: StreetCoverage
    @State private var clearing = false
    #if NAV7
    private let downloadTitle = "Download route map"
    #else
    private let downloadTitle = "Download US streets"
    #endif
    var body: some View {
        Section {
            Text(streets.message).font(.subheadline)
            if streets.busy {
                ProgressView()
                if streets.enabled { Button("Stop preparing") { streets.cancel() } }
            } else {
                Button(downloadTitle, systemImage: "arrow.down.circle") {
                    streets.prepare(route, download: true, ride: ride)
                }
                Button("Use saved streets only", systemImage: "internaldrive") {
                    streets.prepare(route, download: false, ride: ride)
                }
                if streets.enabled { Button("Turn off streets") { streets.disable() } }
                Button("Clear saved streets", role: .destructive) { clearing = true }
            }
        } header: {
            Text("Offline streets")
        } footer: {
            #if NAV7
            Text("Download shares up to eight approximate route areas with OpenFreeMap. Save before joining bike Wi-Fi. Reroutes use saved tiles only. Cache expires after seven days.")
            Text("[OpenFreeMap](https://openfreemap.org/) © [OpenMapTiles](https://openmaptiles.org/) Data from [OpenStreetMap](https://www.openstreetmap.org/copyright)")
            #else
            Text("Download sends approximate areas along this route and any reroutes to US Census TIGERweb. Up to eight areas per route, starting near you. Saved on this phone for up to seven days of reuse. Streets are for context only.")
            #endif
        }
        .confirmationDialog("Clear all saved street areas?", isPresented: $clearing) {
            Button("Clear saved streets", role: .destructive) { streets.clear() }
        }
    }
}
#endif
