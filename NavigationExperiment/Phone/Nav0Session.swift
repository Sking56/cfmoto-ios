@preconcurrency import CoreLocation
import Combine
import Foundation
import UIKit

@MainActor
final class Nav0Session: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    enum State: Equatable { case idle, authorizing, running, stopping, finished }

    @Published private(set) var state: State = .idle
    @Published private(set) var result: String?
    @Published private(set) var streaming = false
    @Published private(set) var rendered = 0
    @Published private(set) var sent = 0
    @Published private(set) var locationCount = 0
    @Published private(set) var longestGap = 0.0
    @Published private(set) var walkedMeters = 0
    @Published private(set) var elapsed = 0.0
    @Published private(set) var thermal = "Unknown"
    @Published private(set) var peakThermal = "Unknown"
    @Published private(set) var batteryDelta: Double?

    var busy: Bool { state == .authorizing || state == .running || state == .stopping }
    private var activeScene = false
    private var manager: CLLocationManager?
    private var stream: Nav0Stream?
    private var pendingCode: String?
    private var pendingMinutes = 2
    private var runID: UUID?
    private var started: Date?
    private var deadline: Date?
    private var lastLocationTime: Date?
    private var anchor: CLLocation?
    private var distance = 0.0
    private var batteryStart: Float?
    private var batteryWasEnabled = false
    private var monitoringBattery = false
    private var peakThermalLevel = -1
    private var thermalObserver: AnyCancellable?

    func sceneChanged(active: Bool, background: Bool) {
        activeScene = active
        if background && state == .authorizing { stop() }
        if active {
            beginIfAuthorized()
            if state == .running { updateConditions() }
        }
        // An active walk uses the declared location background mode. Locking does not end it.
    }

    func start(code: String, minutes: Int) {
        guard activeScene, !busy, Self.validCode(code) else { return }
        result = nil
        rendered = 0; sent = 0; streaming = false
        locationCount = 0; longestGap = 0; walkedMeters = 0; distance = 0
        elapsed = 0; batteryDelta = nil; thermal = "Unknown"; peakThermal = "Unknown"
        peakThermalLevel = -1
        anchor = nil; lastLocationTime = nil
        pendingCode = code
        pendingMinutes = min(40, max(1, minutes))
        state = .authorizing
        let manager = CLLocationManager()
        self.manager = manager
        manager.delegate = self
        manager.activityType = .fitness
        manager.pausesLocationUpdatesAutomatically = false
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: beginIfAuthorized()
        default: stop(.locationDenied)
        }
    }

    static func validCode(_ code: String) -> Bool {
        code.utf8.count == 6 && code.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) }
    }

    private func beginIfAuthorized() {
        guard state == .authorizing, let manager else { return }
        switch manager.authorizationStatus {
        case .denied, .restricted:
            stop(.locationDenied)
        case .authorizedWhenInUse, .authorizedAlways:
            guard activeScene, let code = pendingCode else { return }
            pendingCode = nil
            let now = Date()
            let end = now.addingTimeInterval(Double(pendingMinutes) * 60)
            started = now; deadline = end; lastLocationTime = now
            let id = UUID()
            runID = id
            let device = UIDevice.current
            batteryWasEnabled = device.isBatteryMonitoringEnabled
            device.isBatteryMonitoringEnabled = true
            monitoringBattery = true
            batteryStart = device.batteryLevel >= 0 ? device.batteryLevel : nil
            state = .running
            thermalObserver = NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)
                .sink { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.state == .running || self.state == .stopping else { return }
                        self.updateConditions()
                    }
                }
            updateConditions()
            let stream = Nav0Stream(code: code, deadline: end, update: { [weak self] stats in
                Task { @MainActor [weak self] in self?.receive(stats, id: id) }
            }, completed: { [weak self] reason, stats in
                Task { @MainActor [weak self] in self?.complete(reason, stats: stats, id: id) }
            })
            self.stream = stream
            manager.startUpdatingLocation()
            stream.start()
        default: break
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard self.manager === manager else { return }
        if state == .authorizing {
            beginIfAuthorized()
        } else if state == .running && manager.authorizationStatus != .authorizedWhenInUse
                    && manager.authorizationStatus != .authorizedAlways {
            stop(.locationDenied)
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard self.manager === manager, state == .running, let started else { return }
        let now = Date()
        if let deadline, now >= deadline { stop(.timeLimit); return }
        for location in locations.sorted(by: { $0.timestamp < $1.timestamp }) {
            let time = location.timestamp
            guard CLLocationCoordinate2DIsValid(location.coordinate), location.horizontalAccuracy >= 0,
                  time >= started, time <= now.addingTimeInterval(5),
                  let last = lastLocationTime, time > last else { continue }
            locationCount += 1
            longestGap = max(longestGap, time.timeIntervalSince(last))
            lastLocationTime = time
            // Keep a temporary anchor to suppress stationary GPS jitter.
            guard location.horizontalAccuracy <= 50 else { continue }
            if let anchor {
                let seconds = time.timeIntervalSince(anchor.timestamp)
                let delta = location.distance(from: anchor)
                if seconds > 60 || delta > max(15, seconds * 4 + min(location.horizontalAccuracy, 20)) {
                    self.anchor = location
                } else if delta >= max(5, min(location.horizontalAccuracy, 20)) {
                    distance = min(1_000_000, distance + delta)
                    self.anchor = location
                    walkedMeters = Int(distance / 10) * 10
                    stream?.setProgress(walkedMeters)
                }
            } else {
                anchor = location
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard self.manager === manager else { return }
        if (error as? CLError)?.code == .locationUnknown { return }
        stop((error as? CLError)?.code == .denied ? .locationDenied : .locationFailure)
    }

    func stop(_ reason: Nav0End = .stopped) {
        guard busy, state != .stopping else { return }
        stopLocation()
        pendingCode = nil
        if let stream {
            state = .stopping
            stream.stop(reason)
        } else {
            finish(reason)
        }
    }

    private func receive(_ stats: Nav0StreamStats, id: UUID) {
        guard runID == id, state == .running else { return }
        rendered = stats.rendered; sent = stats.sent; streaming = stats.streaming
        updateConditions()
    }

    private func complete(_ reason: Nav0End, stats: Nav0StreamStats, id: UUID) {
        guard runID == id else { return }
        rendered = stats.rendered; sent = stats.sent
        finish(reason)
    }

    private func stopLocation() {
        manager?.stopUpdatingLocation()
        manager?.delegate = nil
        manager = nil
        anchor = nil
    }

    private func finish(_ reason: Nav0End) {
        stopLocation()
        updateConditions()
        if monitoringBattery {
            UIDevice.current.isBatteryMonitoringEnabled = batteryWasEnabled
            monitoringBattery = false
        }
        thermalObserver?.cancel()
        thermalObserver = nil
        stream = nil; runID = nil; pendingCode = nil
        started = nil; deadline = nil; lastLocationTime = nil
        batteryStart = nil
        streaming = false
        result = reason.message
        state = .finished
    }

    private func updateConditions() {
        let now = Date()
        if let started {
            elapsed = max(0, now.timeIntervalSince(started))
            if let deadline { elapsed = min(elapsed, max(0, deadline.timeIntervalSince(started))) }
            if let lastLocationTime {
                let gapEnd = min(now, deadline ?? now)
                longestGap = max(longestGap, max(0, gapEnd.timeIntervalSince(lastLocationTime)))
            }
        }
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal = "Nominal"
        case .fair: thermal = "Fair"
        case .serious: thermal = "Serious"
        case .critical: thermal = "Critical"
        @unknown default: thermal = "Unknown"
        }
        let level = ProcessInfo.processInfo.thermalState.rawValue
        if level > peakThermalLevel {
            peakThermalLevel = level
            peakThermal = thermal
        }
        if monitoringBattery {
            let level = UIDevice.current.batteryLevel
            if level >= 0 {
                if batteryStart == nil { batteryStart = level }
                if let batteryStart { batteryDelta = Double(level - batteryStart) * 100 }
            }
        }
    }
}
