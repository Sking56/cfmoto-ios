#if NAV13
import Foundation
@preconcurrency import CoreLocation
import NavPlanning
import Observation
import UIKit

/// Optional, foreground-only origin for displaying search distances.
/// Only an explicit tap requests authorization. No continuous updates.
@MainActor @Observable
final class SearchDistanceOrigin: NSObject, @preconcurrency CLLocationManagerDelegate {
    private(set) var coordinate: RouteCoordinate?
    private(set) var message: String?
    @ObservationIgnored private var permissionRequest: CLLocationManager?

    func requestDistances() {
        guard UIApplication.shared.applicationState == .active else { return }
        let permission = CLLocationManager()
        switch permission.authorizationStatus {
        case .notDetermined:
            permissionRequest = permission
            permission.delegate = self
            permission.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            refresh()
            if coordinate == nil { message = "Finding your location…" }
        default:
            message = "Allow location access in Settings to show distances."
        }
    }

    private static let maximumAge: TimeInterval = 60
    private static let maximumAccuracy: CLLocationAccuracy = 200

    @ObservationIgnored private var manager: CLLocationManager?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var foregroundObserver: NSObjectProtocol?

    func refresh() {
        cancel()
        guard UIApplication.shared.applicationState == .active else { return }

        let manager = CLLocationManager()
        guard Self.authorized(manager.authorizationStatus) else {
            if manager.authorizationStatus != .notDetermined {
                message = "Allow location access in Settings to show distances."
            }
            return
        }

        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.cancel() }
        }

        if let cached = manager.location, accept(cached) { return }
        self.manager = manager
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.allowsBackgroundLocationUpdates = false
        manager.delegate = self
        timeout = Task { @MainActor [weak self, weak manager] in
            do { try await Task.sleep(for: .seconds(15)) } catch { return }
            guard let self, let manager, self.manager === manager else { return }
            self.unavailable()
        }
        manager.requestLocation()
    }

    /// Clears the origin and stops any outstanding request and timers.
    func cancel() {
        permissionRequest?.delegate = nil
        permissionRequest = nil
        message = nil
        stopRequest()
        expiry?.cancel()
        expiry = nil
        if let foregroundObserver {
            NotificationCenter.default.removeObserver(foregroundObserver)
            self.foregroundObserver = nil
        }
        coordinate = nil
    }

    private static func authorized(_ status: CLAuthorizationStatus) -> Bool {
        status == .authorizedWhenInUse || status == .authorizedAlways
    }

    private func stopRequest() {
        timeout?.cancel()
        timeout = nil
        manager?.delegate = nil
        manager?.stopUpdatingLocation()
        manager = nil
    }

    @discardableResult
    private func accept(_ location: CLLocation) -> Bool {
        let age = Date().timeIntervalSince(location.timestamp)
        guard UIApplication.shared.applicationState == .active,
              age.isFinite, age >= -5, age < Self.maximumAge,
              location.horizontalAccuracy.isFinite,
              (0...Self.maximumAccuracy).contains(location.horizontalAccuracy),
              CLLocationCoordinate2DIsValid(location.coordinate),
              let point = try? RouteCoordinate(latitude: location.coordinate.latitude,
                                               longitude: location.coordinate.longitude) else { return false }

        stopRequest()
        message = nil
        coordinate = point
        expiry?.cancel()
        let remaining = Self.maximumAge - max(0, age)
        expiry = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
            self?.cancel()
        }
        return true
    }

    private func unavailable() {
        cancel()
        message = "Location unavailable. Retry or compare places by address."
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if permissionRequest === manager {
            guard manager.authorizationStatus != .notDetermined else { return }
            permissionRequest = nil
            manager.delegate = nil
            if Self.authorized(manager.authorizationStatus) { refresh() }
            return
        }
        guard self.manager === manager else { return }
        if !Self.authorized(manager.authorizationStatus) { cancel() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard self.manager === manager else { return }
        guard Self.authorized(manager.authorizationStatus) else { cancel(); return }
        // Prefer the newest usable fix if Core Location delivers a batch.
        for location in locations.reversed() {
            if accept(location) { return }
        }
        unavailable()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard self.manager === manager else { return }
        unavailable()
    }
}
#endif
