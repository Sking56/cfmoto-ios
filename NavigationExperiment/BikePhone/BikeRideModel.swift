import Foundation
import Observation
import UIKit
import Network
@preconcurrency import CoreLocation
import NavPlanning
import NavManeuvers
import NavProjection
#if NAV15
import PlannerState
#endif

@MainActor @Observable
final class BikeRideModel: NSObject, @preconcurrency CLLocationManagerDelegate {
    private(set) var busy = false
    private(set) var status = "Ready"
    private(set) var stats = RideStats(rendered: 0, sent: 0, streaming: false, card: nil)
    private(set) var fixes = 0
    private(set) var longestGap: TimeInterval = 0
    let diagnostics = BikeDiagnostics()
    @ObservationIgnored var roadMap: DashboardRoadMap?
    #if NAV6
    @ObservationIgnored weak var streetCoverage: StreetCoverage?

    func install(_ map: DashboardRoadMap?) {
        guard busy, !stopping else { return }
        roadMap = map
        stream?.updateRoadMap(map)
    }
    #endif
    private(set) var reroutingEnabled = false
    private(set) var requests = 0
    private(set) var replacements = 0
    @ObservationIgnored private var rerouting: ReroutingSession?

    @ObservationIgnored private var manager: CLLocationManager?
    @ObservationIgnored private var stream: RideStream?
    @ObservationIgnored private var pairing: BikePairing?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var runID: UUID?
    @ObservationIgnored private var attemptID: UUID?
    @ObservationIgnored private var started: Date?
    @ObservationIgnored private var deadline: Date?
    @ObservationIgnored private var lastFix: Date?
    @ObservationIgnored private var stopping = false
    @ObservationIgnored private var recovery: DashboardRecovery?
    @ObservationIgnored private var theme: CardTheme = .dark
    @ObservationIgnored private var verifying = false
    @ObservationIgnored private var latestFix: (RideFix, Double)?

    private(set) var guiding = false
    private(set) var changingGuidance = false
    private(set) var minutes = 0
    @ObservationIgnored private var preferences: RiderPreferences?

    private func configureRerouting(to destination: Destination?, provider: any RouteProviding, id: UUID) {
        cancelRerouting()
        requests = 0
        replacements = 0
        reroutingEnabled = destination != nil
        rerouting = destination.map { target in
            ReroutingSession(destination: target, provider: provider,
                             currentFix: { [weak self] in self?.latestFix })
        }
        #if NAV6
        rerouting?.didReplace = { [weak self] route in
            guard let self, self.runID == id, !self.stopping else { return }
            self.streetCoverage?.extend(route, ride: self)
        }
        #endif
    }

    #if NAV15
    @ObservationIgnored private var arrivals = ArrivalGate()
    let trip = TripPlan()
    let nextLeg = NextLegPlanner()
    private var tripAvoidances = RouteAvoidances()
    private(set) var awaitingFix = false

    var tripLocked: Bool { changingGuidance || stopping || (busy && !stats.streaming) }

    func startTrip(at destination: Destination, avoidances: RouteAvoidances) {
        trip.begin(destination)
        tripAvoidances = avoidances
    }

    func retryLeg() {
        guard trip.active, let target = trip.stops.first, busy, !guiding, !changingGuidance,
              !stopping, let attempt = attemptID, stream != nil else { return }
        trip.issue = nil
        nextLeg.cancel()
        guard let fix = latestFix?.0, (0...5).contains(Date().timeIntervalSince(fix.timestamp)) else {
            awaitingFix = true
            return
        }
        awaitingFix = false
        let provider = AvoidingRouteProvider(provider: MapKitRouteProvider(), avoidances: tripAvoidances)
        nextLeg.calculate(from: fix.coordinate, to: target, provider: provider) { [weak self] route in
            guard let self, self.attemptID == attempt, !self.stopping, !self.guiding,
                  self.trip.active, self.trip.stops.first == target else { return }
            self.setGuidance(route, destination: target, avoidances: self.tripAvoidances)
        }
    }

    func skipStop() {
        guard trip.active, !tripLocked else { return }
        if guiding {
            setGuidance(nil, destination: nil, avoidances: tripAvoidances, skipping: true)
        } else {
            advanceTrip()
        }
    }

    private func advanceTrip() {
        nextLeg.cancel()
        awaitingFix = false
        if trip.advance() != nil { retryLeg() }
    }

    private func clearTrip() {
        nextLeg.cancel()
        awaitingFix = false
        trip.end()
    }
    #endif

    #if NAV12
    func setGuidance(_ route: RouteModel?, destination: Destination?, avoidances: RouteAvoidances, skipping: Bool = false, detour: Bool = false) {
        guard let stream, let id = runID, busy, !stopping, !changingGuidance else { return }
        #if NAV16
        if detour {
            guard guiding, !tripLocked, route != nil, let destination, trip.canDetour(to: destination) else { return }
        }
        #endif
        changingGuidance = true
        #if NAV15
        arrivals.beginChange()
        nextLeg.cancel()
        awaitingFix = false
        #endif
        cancelRerouting()
        stream.setGuidance(route) { [weak self, weak stream] accepted in
            // Arrival, change acknowledgement and disconnect must reach the
            // main queue in the same order as the serial RideStream callbacks.
            DispatchQueue.main.async { [weak self, weak stream] in
                guard let self, let stream, self.stream === stream, self.runID == id, !self.stopping else { return }
                self.changingGuidance = false
                #if NAV15
                if self.arrivals.acknowledge(accepted: accepted) {
                    self.arrivedAtStop()
                    return
                }
                #endif
                guard accepted else {
                    self.status = "Could not change guidance"
                    #if NAV15
                    self.trip.issue = self.status
                    #endif
                    return
                }
                self.guiding = route != nil
                self.configureRerouting(to: self.preferences?.automaticRerouting == true ? destination : nil,
                                        provider: AvoidingRouteProvider(provider: MapKitRouteProvider(), avoidances: avoidances), id: id)
                if let route { self.streetCoverage?.extend(route, ride: self) }
                else { self.streetCoverage?.clearRoute() }
                self.status = self.guiding ? "Guidance active" : "Map active"
                #if NAV15
                #if NAV16
                if detour, let destination {
                    self.trip.beginDetour(to: destination)
                    return
                }
                #endif
                if skipping { self.advanceTrip() }
                else if let destination { self.startTrip(at: destination, avoidances: avoidances) }
                else { self.clearTrip() }
                #endif
            }
        }
    }
    #endif

    func start(route: RouteModel?, service: NWEndpoint, minutes: Int, daylight: Bool, retryOnce: Bool, pairing: BikePairing,
               rerouteTo destination: Destination? = nil, preferences: RiderPreferences? = nil,
               provider: any RouteProviding = MapKitRouteProvider()) {
        guard !busy, UIApplication.shared.applicationState == .active else { return }
        guard [1, 5, 30].contains(minutes) || (minutes == 0 && preferences != nil) else {
            status = "Choose a 1, 5, or 30 minute ride."
            return
        }
        let manager = CLLocationManager()
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: break
        default:
            status = "Location permission is required."
            return
        }
        let id = UUID()
        let now = Date()
        let end = minutes == 0 ? Date.distantFuture : now.addingTimeInterval(Double(minutes) * 60)
        configureRerouting(to: destination, provider: provider, id: id)
        self.preferences = preferences
        guiding = route != nil
        changingGuidance = false
        self.minutes = minutes
        runID = id
        started = now
        deadline = end
        lastFix = nil
        stopping = false
        recovery = DashboardRecovery(service: service, deadline: end, enabled: retryOnce)
        theme = daylight ? .daylight : .dark
        fixes = 0
        longestGap = 0
        stats = RideStats(rendered: 0, sent: 0, streaming: false, card: nil)
        #if NAV8
        streetCoverage?.resumeForRide()
        #if NAV10
        if let route { streetCoverage?.updateRoute(route) }
        #endif
        #endif
        busy = true
        status = "Connecting and waiting for location"
        self.pairing = pairing
        self.manager = manager
        diagnostics.begin()
        #if NAV8
        diagnostics.automaticMap = streetCoverage?.enabled == true
        #if NAV9
        diagnostics.liveMap = streetCoverage?.liveEnabled == true
        #endif
        #endif
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.delegate = self
        manager.startUpdatingLocation()
        clock = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self, self.runID == id, !self.stopping else { return }
                let now = Date()
                self.updateGap(now)
                self.diagnostics.sample(stats: self.stats, fixes: self.fixes, longestGap: self.longestGap)
                if now >= end {
                    self.end(.timeLimit)
                    return
                }
                if self.verifying, self.pairing?.busy == false {
                    self.end(.transportFailure)
                    return
                }
            }
        }
        let attempt = UUID()
        attemptID = attempt
        connect(route: route, service: service, end: end, id: id, attempt: attempt)
    }

    private func verify(route: RouteModel?, checkpoint: DashboardCheckpoint?, end: Date, id: UUID) {
        guard let pairing else { return }
        status = "Verifying bike"
        verifying = true
        let verification = UUID()
        attemptID = verification
        pairing.verify(recovering: true) { [weak self] endpoint in
            guard let self, self.runID == id, self.attemptID == verification, !self.stopping else { return }
            guard Date() < end else { self.end(.timeLimit); return }
            guard self.recovery?.accept(endpoint, foreground: UIApplication.shared.applicationState == .active,
                                        now: Date()) == true else {
                self.end(.transportFailure)
                return
            }
            self.verifying = false
            self.diagnostics.recordRetry()
            self.connect(route: route, service: endpoint, end: end, id: id, attempt: verification, checkpoint: checkpoint)
        }
    }

    private func arrivedAtStop() {
        guiding = false
        cancelRerouting()
        rerouting = nil
        reroutingEnabled = false
        #if NAV12
        streetCoverage?.clearRoute()
        #endif
        status = "Arrived · Map active"
        #if NAV15
        advanceTrip()
        #endif
    }

    private func connect(route: RouteModel?, service: NWEndpoint, end: Date, id: UUID, attempt: UUID, checkpoint: DashboardCheckpoint? = nil) {
        #if NAV15
        arrivals = ArrivalGate()
        #endif
        do {
            let stream = try RideStream(route: route, dashboardService: service, deadline: end, theme: theme,
                                        checkpoint: checkpoint, roadMap: roadMap, preferences: preferences,
                                        onArrival: { [weak self] in
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.runID == id, self.attemptID == attempt, !self.stopping else { return }
                    #if NAV15
                    guard self.guiding, self.arrivals.arrival() else { return }
                    #endif
                    self.arrivedAtStop()
                }
            }, update: { [weak self] stats in
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.runID == id, self.attemptID == attempt, !self.stopping else { return }
                    guard stats.rendered >= self.stats.rendered, stats.sent >= self.stats.sent else { return }
                    self.stats = stats
                    if stats.streaming && !self.changingGuidance {
                        self.status = self.guiding ? "Guidance active" : "Map active"
                    }
                    if self.guiding, !self.changingGuidance, !stats.mapOnly, let stream = self.stream, let rerouting = self.rerouting, Date() < end {
                        rerouting.observe(stats: stats, course: self.latestFix?.1 ?? -1, stream: stream)
                        self.requests = rerouting.requests
                        self.replacements = rerouting.replacements
                    }
                }
            }, completed: { [weak self] reason, stats in
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.runID == id, self.attemptID == attempt else { return }
                    self.cancelRerouting()
                    self.stream = nil
                    #if NAV15
                    self.nextLeg.cancel()
                    self.awaitingFix = false
                    #endif
                    // Keep the checkpoint only for the immediate retry, never in the final UI.
                    self.stats = RideStats(rendered: stats.rendered, sent: stats.sent, streaming: false,
                                           card: nil, dashboard: stats.dashboard, mapFrames: stats.mapFrames)
                    self.changingGuidance = false
                    if !self.stopping, stats.checkpoint != nil || stats.mapOnly, self.recovery?.request(reason, sent: stats.sent,
                            foreground: UIApplication.shared.applicationState == .active, now: Date()) == true {
                        self.diagnostics.sample(stats: stats, fixes: self.fixes, longestGap: self.longestGap)
                        self.stats = RideStats(rendered: 0, sent: 0, streaming: false, card: nil)
                        self.verify(route: stats.checkpoint?.activeRoute, checkpoint: stats.checkpoint, end: end, id: id)
                    } else {
                        self.finish(reason)
                    }
                }
            })
            self.stream = stream
            status = "Connecting and waiting for location"
            // A fix may arrive while the dashboard is being reverified.
            // GeometrySession rejects duplicates and fixes older than five seconds.
            if let (fix, course) = latestFix { stream.receive(fix, course: course) }
            stream.start()
            #if NAV15
            if route == nil && trip.active {
                guiding = false
                retryLeg()
            }
            #endif
        } catch {
            finish(.renderFailure)
        }
    }

    private func cancelRerouting() {
        guard let rerouting else { return }
        rerouting.cancel()
        requests = rerouting.requests
        replacements = rerouting.replacements
    }

    func stop() {
        end(.stopped)
    }

    private func end(_ reason: RideEnd) {
        guard busy, !stopping else { return }
        stopping = true
        #if NAV15
        nextLeg.cancel()
        awaitingFix = false
        #endif
        #if NAV8
        streetCoverage?.cancel()
        #endif
        cancelRerouting()
        updateGap(Date())
        stopLocation()
        clock?.cancel()
        clock = nil
        if pairing?.busy == true { pairing?.stop() }
        status = "Stopping"
        if let stream {
            stream.stop(reason)
        } else {
            finish(reason)
        }
    }

    private func stopLocation() {
        manager?.stopUpdatingLocation()
        manager?.delegate = nil
        manager = nil
    }

    private func finish(_ reason: RideEnd) {
        updateGap(Date())
        stopLocation()
        clock?.cancel()
        clock = nil
        if pairing?.busy == true { pairing?.stop() }
        pairing = nil
        stream = nil
        recovery = nil
        #if NAV6
        streetCoverage?.cancel()
        streetCoverage = nil
        #endif
        roadMap = nil
        cancelRerouting()
        rerouting = nil
        latestFix = nil
        runID = nil
        attemptID = nil
        verifying = false
        started = nil
        deadline = nil
        lastFix = nil
        stopping = false
        #if NAV15
        if trip.active { clearTrip() }
        #endif
        busy = false
        guiding = false
        changingGuidance = false
        preferences = nil
        diagnostics.sample(stats: stats, fixes: fixes, longestGap: longestGap)
        diagnostics.end()
        switch reason {
        case .timeLimit: status = diagnostics.sent > 0 ? "Test finished" : "Time limit reached before video started"
        case .receiverClosed: status = "Dashboard disconnected"
        case .transportFailure: status = "Dashboard connection failed"
        default: status = reason.message
        }
    }

    private func updateGap(_ now: Date) {
        guard let anchor = lastFix ?? started else { return }
        longestGap = max(longestGap, max(0, min(now, deadline ?? now).timeIntervalSince(anchor)))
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
            longestGap = max(longestGap, max(0, time.timeIntervalSince(lastFix ?? started)))
            lastFix = time
            fixes += 1
            let speed = location.speed.isFinite && location.speed >= 0 ? location.speed : nil
            let fix = RideFix(coordinate: coordinate, timestamp: time,
                              accuracy: location.horizontalAccuracy, speed: speed)
            latestFix = (fix, location.course)
            stream?.receive(fix, course: location.course)
            #if NAV15
            if awaitingFix { retryLeg() }
            #endif
            #if NAV8
            #if NAV10
            streetCoverage?.updateMotion(speed: speed, course: location.course)
            #endif
            streetCoverage?.follow(coordinate, ride: self)
            #endif
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard self.manager === manager, busy, !stopping else { return }
        if (error as? CLError)?.code == .locationUnknown { return }
        end((error as? CLError)?.code == .denied ? .locationDenied : .locationFailure)
    }
}
