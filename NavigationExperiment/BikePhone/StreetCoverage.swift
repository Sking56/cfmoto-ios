#if NAV6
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
    @ObservationIgnored private let loader = RoadLoader()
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
                    self.message = "Outside US coverage. Route guidance remains available."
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
        prepare(route, download: online, ride: ride)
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
    var body: some View {
        Section {
            Text(streets.message).font(.subheadline)
            if streets.busy {
                ProgressView()
                if streets.enabled { Button("Stop preparing") { streets.cancel() } }
            } else {
                Button("Download US streets", systemImage: "arrow.down.circle") {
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
            Text("Download sends approximate areas along this route and any reroutes to US Census TIGERweb. Up to eight areas per route, starting near you. Saved on this phone for up to seven days of reuse. Streets are for context only.")
        }
        .confirmationDialog("Clear all saved street areas?", isPresented: $clearing) {
            Button("Clear saved streets", role: .destructive) { streets.clear() }
        }
    }
}
#endif
