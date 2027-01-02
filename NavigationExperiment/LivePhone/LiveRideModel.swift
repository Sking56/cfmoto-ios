import Foundation
import Observation
import UIKit
@preconcurrency import CoreLocation
import NavPlanning
import NavManeuvers
import NavProjection

@MainActor @Observable
final class LiveRideModel: NSObject, @preconcurrency CLLocationManagerDelegate {
    private(set) var busy = false
    private(set) var status = "Ready"
    private(set) var stats = RideStats(rendered: 0, sent: 0, streaming: false, card: nil)
    private(set) var fixes = 0
    private(set) var longestGap: Double = 0

    @ObservationIgnored private var manager: CLLocationManager?
    @ObservationIgnored private var stream: RideStream?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var runID: UUID?
    @ObservationIgnored private var started: Date?
    @ObservationIgnored private var deadline: Date?
    @ObservationIgnored private var lastFix: Date?
    @ObservationIgnored private var stopping = false

    override init() {
        super.init()
    }

    func start(route: RouteModel, code: String) {
        guard !busy, UIApplication.shared.applicationState == .active else { return }
        guard code.utf8.count == 6,
              code.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) }) else {
            status = "Enter a six-digit uppercase hexadecimal receiver code."
            return
        }
        let manager = CLLocationManager()
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: break
        default:
            status = "Location permission is required. Enable access in Settings or return to the planner."
            return
        }
        let id = UUID()
        let now = Date()
        let end = now.addingTimeInterval(300)
        do {
            #if NAV3
            let movingRoute = true
            #else
            let movingRoute = false
            #endif
            let stream = try RideStream(route: route, code: code, deadline: end, movingRoute: movingRoute, update: { [weak self] stats in
                Task { @MainActor [weak self] in
                    guard let self, self.runID == id, !self.stopping else { return }
                    guard stats.rendered >= self.stats.rendered, stats.sent >= self.stats.sent else { return }
                    self.stats = stats
                    if stats.streaming { self.status = "Streaming live ride" }
                }
            }, completed: { [weak self] reason, stats in
                Task { @MainActor [weak self] in
                    guard let self, self.runID == id else { return }
                    self.finish(reason, stats: stats)
                }
            })
            self.stream = stream
        } catch {
            status = "Unable to prepare the ride stream."
            return
        }
        runID = id
        started = now
        deadline = end
        lastFix = nil
        stopping = false
        fixes = 0
        longestGap = 0
        stats = RideStats(rendered: 0, sent: 0, streaming: false, card: nil)
        busy = true
        status = "Connecting and waiting for location"
        self.manager = manager
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.delegate = self
        stream?.start()
        manager.startUpdatingLocation()
        clock = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self, self.runID == id, !self.stopping else { return }
                let now = Date()
                self.updateGap(now)
                if now >= end {
                    self.end(.timeLimit)
                    return
                }
            }
        }
    }

    func stop() {
        end(.stopped)
    }

    private func end(_ reason: RideEnd) {
        guard busy, !stopping else { return }
        stopping = true
        updateGap(Date())
        stopLocation()
        clock?.cancel()
        clock = nil
        status = "Stopping"
        stream?.stop(reason)
    }

    private func stopLocation() {
        manager?.stopUpdatingLocation()
        manager?.delegate = nil
        manager = nil
    }

    private func finish(_ reason: RideEnd, stats: RideStats) {
        updateGap(Date())
        stopLocation()
        clock?.cancel()
        clock = nil
        stream = nil
        runID = nil
        started = nil
        deadline = nil
        lastFix = nil
        stopping = false
        busy = false
        self.stats = stats
        status = reason.message
    }

    private func updateGap(_ now: Date) {
        guard let anchor = lastFix ?? started else { return }
        let until = min(now, deadline ?? now)
        longestGap = max(longestGap, max(0, until.timeIntervalSince(anchor)))
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard self.manager === manager, busy, !stopping else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: break
        default: end(.locationDenied)
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard self.manager === manager, busy, !stopping, let started, let deadline else { return }
        let now = Date()
        guard now < deadline else { end(.timeLimit); return }
        for location in locations.sorted(by: { $0.timestamp < $1.timestamp }) {
            let time = location.timestamp
            let age = now.timeIntervalSince(time)
            guard age.isFinite, (0...5).contains(age), time >= started,
                  lastFix.map({ time > $0 }) ?? true,
                  location.horizontalAccuracy.isFinite,
                  (0...100).contains(location.horizontalAccuracy),
                  let coordinate = try? RouteCoordinate(latitude: location.coordinate.latitude,
                                                        longitude: location.coordinate.longitude) else { continue }
            if let lastFix {
                longestGap = max(longestGap, time.timeIntervalSince(lastFix))
            } else {
                longestGap = max(longestGap, time.timeIntervalSince(started))
            }
            lastFix = time
            fixes += 1
            let speed = location.speed.isFinite && location.speed >= 0 ? location.speed : nil
            let fix = RideFix(coordinate: coordinate, timestamp: time,
                              accuracy: location.horizontalAccuracy, speed: speed)
            #if NAV3
            stream?.receive(fix, course: location.course)
            #else
            stream?.receive(fix)
            #endif
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard self.manager === manager, busy, !stopping else { return }
        if (error as? CLError)?.code == .locationUnknown { return }
        end((error as? CLError)?.code == .denied ? .locationDenied : .locationFailure)
    }
}
