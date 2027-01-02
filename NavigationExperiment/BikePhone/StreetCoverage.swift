#if NAV8
import Foundation
import NavGeometry
import NavPlanning
import SwiftUI
#if NAV10
import Network
#endif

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

    #if NAV9
    #if NAV10
    var mapBudget = 36
    private(set) var mapRetries = 0
    private(set) var mapRecoveries = 0
    @ObservationIgnored private var recovery = MapRecovery()
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var monitor: NWPathMonitor?
    @ObservationIgnored private var geometry: RouteGeometry?
    @ObservationIgnored private var speed: Double?
    @ObservationIgnored private var course = -1.0
    @ObservationIgnored private var lastPlan: [VectorTile] = []
    @ObservationIgnored private var nextPrediction = 0.0

    func updateMotion(speed: Double?, course: Double) {
        self.speed = speed
        self.course = course
    }

    func clearRoute() {
        geometry = nil
        nextPrediction = 0
        lastPlan = []
        if liveLoader != nil { catchUp() }
    }

    func updateRoute(_ route: RouteModel) {
        guard liveLoader != nil else { return }
        geometry = try? RouteGeometry(route: route)
        lastPlan = []
        nextPrediction = 0
    }

    private func watchConnectivity(id: UUID) {
        let monitor = NWPathMonitor(requiredInterfaceType: .cellular)
        self.monitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self, self.liveRideID == id,
                      self.recovery.connectivityChanged(available: available),
                      self.retryTask != nil, !self.liveLimited else { return }
                self.retryNow()
            }
        }
        monitor.start(queue: DispatchQueue(label: "Nav10.mapConnectivity"))
    }

    private func retryNow() {
        retryTask?.cancel()
        retryTask = nil
        mapRetries += 1
        catchUp()
    }

    private func scheduleRetry(after delay: TimeInterval, id: UUID) {
        guard delay.isFinite else { return }
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(1, delay))) } catch { return }
            guard let self, self.liveRideID == id, !Task.isCancelled else { return }
            self.retryNow()
        }
    }

    private func followLive(_ coordinate: RouteCoordinate, tile: VectorTile,
                            ride: BikeRideModel, live: LiveMapLoader) {
        let now = ProcessInfo.processInfo.systemUptime
        let changed = tile != lastTile
        if !changed && (followTask != nil || retryTask != nil || now < nextPrediction) { return }
        nextPrediction = now + 10
        let plan = PredictiveWindow.tiles(near: coordinate, speed: speed, course: course, route: geometry)
        guard changed || plan != lastPlan else { return }
        lastPlan = plan
        lastTile = tile
        followTask?.cancel()
        let id = UUID()
        followGeneration = id
        let rideID = liveRideID
        followTask = Task { [weak self, weak ride] in
            guard let self, let ride else { return }
            defer { if self.followGeneration == id { self.followTask = nil } }
            if changed { await self.installLiveWindow(near: coordinate, ride: ride, id: id) }
            // A tile change still updates cached detail during a network cooldown.
            guard self.isCurrentWindow(id, ride: ride), !Task.isCancelled, self.retryTask == nil else { return }
            do {
                let result = try await live.fill(near: coordinate, tiles: plan) { [weak self, weak ride] first in
                    guard let self, let ride else { return }
                    await self.didSave(rideID: rideID)
                    if first { await self.installLiveWindow(near: coordinate, ride: ride, id: id) }
                }
                guard self.isCurrentWindow(id, ride: ride), !Task.isCancelled else { return }
                if result.downloaded > 1 {
                    await self.installLiveWindow(near: coordinate, ride: ride, id: id)
                }
                guard self.isCurrentWindow(id, ride: ride), !Task.isCancelled else { return }
                self.liveLimited = result.limited
                if let delay = result.retryAfter {
                    self.message = "Map budget paused · using saved areas"
                    self.scheduleRetry(after: delay, id: rideID)
                    return
                }
                if result.unavailable { throw URLError(.cannotLoadFromNetwork) }
                if result.downloaded > 0 {
                    if self.liveUnavailable { self.mapRecoveries += 1 }
                    self.recovery.succeeded()
                    self.liveUnavailable = false
                }
                self.message = "Live maps · nearby areas saved"
            } catch {
                guard self.isCurrentWindow(id, ride: ride), !Task.isCancelled else { return }
                self.liveUnavailable = true
                self.liveLimited = false
                self.message = "Live maps unavailable · retrying automatically"
                self.scheduleRetry(after: self.recovery.failed(), id: rideID)
            }
        }
    }
    #endif
    private(set) var liveEnabled = false
    private(set) var liveDownloaded = 0
    private(set) var cellularTiles = 0
    private(set) var liveUnavailable = false
    private(set) var liveLimited = false
    @ObservationIgnored private let cache: VectorCache
    @ObservationIgnored private let loader: VectorLoader
    @ObservationIgnored private var liveLoader: LiveMapLoader?
    @ObservationIgnored private var liveRideID = UUID()

    init() {
        let cache = VectorCache()
        self.cache = cache
        loader = VectorLoader(cache: cache)
        liveEnabled = UserDefaults.standard.bool(forKey: "nav9.liveMaps")
        enabled = liveEnabled
        if liveEnabled { message = "Nearby maps load automatically during projection." }
        paused = true
    }

    /// Remember the choice, but start requests only during projection.
    func useSavedMap() {
        guard !clearing else { return }
        enabled = true
        setLiveEnabled(false)
        map = nil
    }

    func setLiveEnabled(_ value: Bool) {
        guard !clearing else { return }
        cancel()
        liveEnabled = value
        UserDefaults.standard.set(value, forKey: "nav9.liveMaps")
        if value {
            enabled = true
            message = "Nearby maps load automatically during projection."
        } else {
            message = enabled ? "Saved areas only." : "Route guidance only"
        }
    }
    #else
    @ObservationIgnored private let loader = VectorLoader()
    #endif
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
        #if NAV9
        // Explicit offline preparation selects saved-map mode for the next ride.
        if !ride.busy && liveEnabled { setLiveEnabled(false) }
        #endif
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
        #if NAV9
        // Live windows already follow the rider. Avoid competing route preparation.
        if liveLoader != nil {
            #if NAV10
            updateRoute(route)
            catchUp()
            #else
            // The active GPS window remains authoritative across reroutes.
            if lastTile == nil { catchUp() }
            #endif
            return
        }
        #endif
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
        #if NAV10
        if let liveLoader {
            followLive(coordinate, tile: tile, ride: ride, live: liveLoader)
            return
        }
        #endif
        if tile == lastTile { return }
        lastTile = tile
        followTask?.cancel()
        let id = UUID()
        followGeneration = id
        #if NAV9 && !NAV10
        if let liveLoader {
            let rideID = liveRideID
            followTask = Task { [weak self, weak ride, liveLoader] in
                guard let self, let ride else { return }
                // Show saved coverage before requesting any network tiles.
                await self.installLiveWindow(near: coordinate, ride: ride, id: id)
                for attempt in 0..<2 {
                    guard self.isCurrentWindow(id, ride: ride), !Task.isCancelled else { return }
                    var unavailable = false
                    do {
                        let result = try await liveLoader.fill(near: coordinate, progress: { [weak self, weak ride] first in
                            guard let self, let ride else { return }
                            await self.didSave(rideID: rideID)
                            if first { await self.installLiveWindow(near: coordinate, ride: ride, id: id) }
                        })
                        // Completed requests belong to this ride even if the tile changed.
                        guard self.liveRideID == rideID else { return }
                        self.liveLimited = self.liveLimited || result.limited
                        guard self.isCurrentWindow(id, ride: ride), !Task.isCancelled else { return }
                        self.liveUnavailable = result.unavailable
                        unavailable = result.unavailable
                        if result.downloaded > 1 {
                            await self.installLiveWindow(near: coordinate, ride: ride, id: id)
                        }
                        if result.limited { break }
                    } catch {
                        guard self.isCurrentWindow(id, ride: ride), !Task.isCancelled else { return }
                        self.liveUnavailable = true
                        unavailable = true
                    }
                    guard unavailable, attempt == 0 else { break }
                    do { try await Task.sleep(nanoseconds: 2_000_000_000) } catch { return }
                }
                if self.followGeneration == id { self.followTask = nil }
            }
            return
        }
        #endif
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

    #if NAV9
    private func didSave(rideID: UUID) {
        if liveRideID == rideID { liveDownloaded += 1 }
    }

    private func isCurrentWindow(_ id: UUID, ride: BikeRideModel) -> Bool {
        followGeneration == id && enabled && !paused && !busy && !clearing &&
            ride.busy && ride.roadMap?.vectorAttribution != false
    }

    private func installLiveWindow(near coordinate: RouteCoordinate, ride: BikeRideModel, id: UUID) async {
        guard isCurrentWindow(id, ride: ride), !Task.isCancelled else { return }
        do {
            let layer = try await loader.window(near: coordinate)
            guard isCurrentWindow(id, ride: ride), !Task.isCancelled else { return }
            outsideCoverage = layer == nil
            map = layer
            ride.install(layer)
            windowLoads += 1
            if layer == nil { windowMisses += 1 }
        } catch { }
    }
    #endif

    private func catchUp() {
        lastTile = nil
        if let latest, let ride = followingRide, ride.busy {
            follow(latest, ride: ride)
        }
    }

    func cancel() {
        guard !clearing else { return }
        generation = UUID()
        #if NAV9
        #if NAV10
        retryTask?.cancel()
        retryTask = nil
        monitor?.cancel()
        monitor = nil
        geometry = nil
        lastPlan = []
        updateMotion(speed: nil, course: -1)
        #endif
        liveRideID = UUID()
        if liveLoader != nil {
            message = "Nearby maps load automatically during projection."
            refreshStorage()
        }
        liveLoader = nil
        #endif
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
        #if NAV9
        liveDownloaded = 0
        cellularTiles = 0
        liveUnavailable = false
        liveLimited = false
        if enabled && liveEnabled {
            let id = liveRideID
            let provider = OpenFreeMapProvider { [weak self] cellular in
                guard cellular else { return }
                Task { @MainActor [weak self] in
                    guard let self, self.liveRideID == id else { return }
                    self.cellularTiles += 1
                }
            }
            #if NAV10
            mapRetries = 0
            mapRecoveries = 0
            recovery = MapRecovery()
            liveLoader = LiveMapLoader(provider: provider, cache: cache,
                                       budget: RollingMapBudget(mebibytes: mapBudget, interval: 600))
            watchConnectivity(id: id)
            #else
            liveLoader = LiveMapLoader(provider: provider, cache: cache)
            #endif
        }
        #endif
        if enabled { message = "Using saved areas during projection." }
        #if NAV9
        if liveLoader != nil { message = "Live maps · using saved areas first" }
        #endif
        refreshStorage()
    }

    func disable() {
        guard !clearing else { return }
        cancel()
        enabled = false
        #if NAV9
        liveEnabled = false
        UserDefaults.standard.set(false, forKey: "nav9.liveMaps")
        #endif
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
    let route: RouteModel?
    let ride: BikeRideModel
    let streets: StreetCoverage
    @State private var clearing = false
    #if NAV9
    @State private var confirmingLive = false
    #endif

    @ViewBuilder private var offlineControls: some View {
        if let route {
            Button(streets.retryDownload ? "Retry download" : "Download route map", systemImage: "arrow.down.circle") {
                streets.prepare(route, download: true, ride: ride)
            }
            Button("Use saved areas only", systemImage: "internaldrive") {
                streets.prepare(route, download: false, ride: ride)
            }
        }
        #if NAV12
        if route == nil {
            Button("Use saved areas only", systemImage: "internaldrive") { streets.useSavedMap() }
        }
        #endif
        if streets.enabled {
            Button("Turn off automatic maps") { streets.disable() }
        }
        if streets.storageCount > 0 {
            Button("Remove saved areas", role: .destructive) { clearing = true }
        }
    }

    var body: some View {
        Section {
            #if NAV9
            Toggle("Live maps", isOn: Binding(
                get: { streets.liveEnabled },
                set: { value in
                    if value { confirmingLive = true } else { streets.setLiveEnabled(false) }
                }
            ))
            .disabled(streets.busy || ride.busy)
            #if NAV10
            if streets.liveEnabled {
                Picker("Map data per 10 min", selection: Binding(get: { streets.mapBudget }, set: { streets.mapBudget = $0 })) {
                    ForEach([12, 36, 72], id: \.self) { amount in
                        Text("\(amount) MiB").tag(amount)
                    }
                }
            }
            #endif
            #endif
            #if NAV12
            let detail = !streets.enabled || (!streets.liveEnabled && streets.storageCount == 0 && streets.map == nil)
                ? "Enable Live maps or choose an available offline map to start." : streets.message
            #else
            let detail = streets.message
            #endif
            Label(detail, systemImage: streets.busy ? "arrow.triangle.2.circlepath" :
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
                #if NAV9
                DisclosureGroup("Offline options") { offlineControls }
                #else
                offlineControls
                #endif
            }
            if streets.storageCount > 0 {
                LabeledContent("Saved areas", value: "\(streets.storageCount) · \(ByteCountFormatter.string(fromByteCount: Int64(streets.storageBytes), countStyle: .file))")
                    .font(.footnote)
            }
        } header: {
            #if NAV9
            Text("Map detail")
            #else
            Text("Offline map")
            #endif
        } footer: {
            #if NAV9
            Text("Live maps load nearby areas automatically. Offline downloads share up to 32 approximate areas with OpenFreeMap. Choosing an offline mode turns live maps off.")
            #else
            Text("Downloads share up to 32 approximate areas with OpenFreeMap. Saved maps last up to 7 days. Reroutes use saved areas only.")
            #endif
            Text("[OpenFreeMap](https://openfreemap.org/) © [OpenMapTiles](https://openmaptiles.org/) Data from [OpenStreetMap](https://www.openstreetmap.org/copyright)")
        }
        #if NAV9
        .confirmationDialog("Enable live maps?", isPresented: $confirmingLive, titleVisibility: .visible) {
            Button("Enable live maps") { streets.setLiveEnabled(true) }
            Button("Cancel", role: .cancel) { }
        } message: {
            #if NAV10
            Text("Live maps share nearby and upcoming areas with OpenFreeMap during projection, including while locked. Downloads can use cellular data and retry automatically. The default budget is 36 MiB per 10 minutes of a session. This stays on until you turn it off.")
            #else
            Text("Until you turn this off, projection can request up to 32 nearby map tiles per ride from OpenFreeMap, including while locked. Requests reveal approximate locations and may use cellular data.")
            #endif
        }
        #endif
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
