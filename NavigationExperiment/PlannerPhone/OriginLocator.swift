import Foundation
@preconcurrency import CoreLocation
import NavPlanning

enum OriginLocationError: LocalizedError {
    case permissionDenied
    case unavailable
    case imprecise
    case timedOut

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Location access was denied. Enable location access in Settings to use your current location."
        case .unavailable:
            return "Your current location is unavailable."
        case .imprecise:
            return "Your location is too imprecise. Enable Precise Location in Settings or move to an open area and try again."
        case .timedOut:
            return "Finding your current location took too long. Please try again."
        }
    }
}

@MainActor final class OriginLocator: NSObject, @preconcurrency CLLocationManagerDelegate {
    private var manager: CLLocationManager?
    private var continuation: CheckedContinuation<RouteCoordinate, Error>?
    private var timeout: Task<Void, Never>?
    private var requestID: UUID?
    private var requestedLocation = false
    private var requestedPermission = false

    override init() {
        super.init()
    }

    func locate() async throws -> RouteCoordinate {
        try Task.checkCancellation()
        cancel()
        let id = UUID()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                requestID = id
                requestedLocation = false
                requestedPermission = false
                let manager = CLLocationManager()
                self.manager = manager
                manager.desiredAccuracy = kCLLocationAccuracyBest
                manager.delegate = self
                timeout = Task { @MainActor [weak self] in
                    do {
                        try await Task.sleep(for: .seconds(20))
                    } catch {
                        return
                    }
                    guard let self, self.requestID == id else { return }
                    self.finish(.failure(OriginLocationError.timedOut))
                }
                handleAuthorization(manager)
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let self, self.requestID == id else { return }
                self.cancel()
            }
        }
    }

    func cancel() {
        guard continuation != nil else { return }
        finish(.failure(CancellationError()))
    }

    private func handleAuthorization(_ manager: CLLocationManager) {
        guard self.manager === manager, continuation != nil else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            if !requestedPermission {
                requestedPermission = true
                manager.requestWhenInUseAuthorization()
            }
        case .authorizedAlways, .authorizedWhenInUse:
            if !requestedLocation {
                requestedLocation = true
                manager.requestLocation()
            }
        case .denied, .restricted:
            finish(.failure(OriginLocationError.permissionDenied))
        @unknown default:
            finish(.failure(OriginLocationError.unavailable))
        }
    }

    private func finish(_ result: Result<RouteCoordinate, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        requestID = nil
        timeout?.cancel()
        timeout = nil
        manager?.delegate = nil
        manager?.stopUpdatingLocation()
        manager = nil
        continuation.resume(with: result)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        handleAuthorization(manager)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard self.manager === manager, continuation != nil else { return }
        let now = Date()
        let fresh = locations.filter {
            let age = now.timeIntervalSince($0.timestamp)
            return age.isFinite && (-5...60).contains(age)
        }
        guard let location = fresh.last(where: {
            $0.horizontalAccuracy.isFinite && (0...1000).contains($0.horizontalAccuracy)
        }) else {
            let hasImpreciseFix = fresh.contains {
                $0.horizontalAccuracy.isFinite && $0.horizontalAccuracy > 1000
            }
            finish(.failure(hasImpreciseFix ? OriginLocationError.imprecise : OriginLocationError.unavailable))
            return
        }
        guard let coordinate = try? RouteCoordinate(latitude: location.coordinate.latitude,
                                                    longitude: location.coordinate.longitude) else {
            finish(.failure(OriginLocationError.unavailable))
            return
        }
        finish(.success(coordinate))
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard self.manager === manager, continuation != nil else { return }
        if let locationError = error as? CLError, locationError.code == .denied {
            finish(.failure(OriginLocationError.permissionDenied))
        } else {
            finish(.failure(OriginLocationError.unavailable))
        }
    }
}
