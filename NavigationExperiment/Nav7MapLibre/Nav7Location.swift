import CoreLocation
import Combine

/// Count delivery only. Coordinates never enter the map, logs or storage.
@MainActor
final class Nav7Location: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var status = "Location off"
    private let manager = CLLocationManager()
    private var active = false
    private var count = 0

    func start() {
        active = true
        count = 0
        manager.delegate = self
        updateAuthorization()
    }

    func stop() {
        active = false
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        status = "Stopped · \(count) fixes"
    }

    private func updateAuthorization() {
        guard active else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            status = "Waiting for permission"
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            manager.activityType = .otherNavigation
            manager.desiredAccuracy = kCLLocationAccuracyBest
            manager.showsBackgroundLocationIndicator = true
            manager.allowsBackgroundLocationUpdates = true
            manager.pausesLocationUpdatesAutomatically = false
            manager.startUpdatingLocation()
            status = "Waiting for location"
        default:
            manager.stopUpdatingLocation()
            status = "Location unavailable · foreground only"
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.updateAuthorization() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let delivered = locations.count
        Task { @MainActor in
            guard self.active else { return }
            self.count += delivered
            self.status = "\(self.count) location fixes"
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            if self.active { self.status = "Location interrupted" }
        }
    }
}
