import Foundation
import CoreMedia
import CoreVideo
import CoreGraphics
import Network
import CapturedVideo
import EasyConnectTransport
import NavPlanning
import NavManeuvers
import NavGeometry

public typealias DashboardRoadMap = RoadMap

/// A privacy-safe projection of transport evidence. No peer or protocol payloads are retained.
public struct DashboardStatus: Sendable {
    public let wakeAccepted: Bool
    public let handshakeSteps: Int
    public let handshakeTotal: Int
    public let videoStarted: Bool
    public let videoPulled: Bool
    public let firstFrameMS: Int?
    public let encoderResets: Int
    public let failure: EasyConnectTestError?
    public let phase: EasyConnectTestPhase
    public let failedDuring: EasyConnectTestPhase?

    public init(snapshot: EasyConnectTestSnapshot) {
        wakeAccepted = snapshot.wakeAccepted
        handshakeSteps = snapshot.handshakeSteps
        handshakeTotal = snapshot.handshakeTotal
        videoStarted = snapshot.startChannel != nil
        videoPulled = snapshot.pullChannel != nil
        firstFrameMS = snapshot.firstFrameMS
        encoderResets = snapshot.encoderResets
        failure = snapshot.failure == .stopped ? nil : snapshot.failure
        failedDuring = snapshot.failedDuring
        phase = snapshot.phase
    }
}

/// In-memory state for a single dashboard reconnect. Its contents are intentionally opaque.
public struct DashboardCheckpoint: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    fileprivate let geometry: GeometrySession
    fileprivate let service: NWEndpoint
    fileprivate let deadline: Date
    fileprivate let route: RouteModel
    fileprivate let fix: RideFix?

    init(geometry: GeometrySession, service: NWEndpoint, deadline: Date, route: RouteModel, fix: RideFix? = nil) {
        self.geometry = geometry
        self.service = service
        self.deadline = deadline
        self.route = route
        self.fix = fix
    }

    public var activeRoute: RouteModel { route }

    func restoredGeometry(route: RouteModel, service: NWEndpoint, deadline: Date) throws -> GeometrySession {
        guard self.route == route, self.service == service, self.deadline == deadline else {
            throw EasyConnectTestError.invalidConfiguration
        }
        return geometry
    }

    public var description: String { "DashboardCheckpoint" }
    public var debugDescription: String { description }
}

public struct RideStats: Sendable {
    public let rendered: Int
    public let sent: Int
    public let streaming: Bool
    public let card: DashboardCard?
    public let fix: RideFix?
    public let approachingStart: Bool
    public let preview: CGImage?
    public let dashboard: DashboardStatus?
    public let checkpoint: DashboardCheckpoint?

    public init(rendered: Int, sent: Int, streaming: Bool, card: DashboardCard?, preview: CGImage? = nil,
                dashboard: DashboardStatus? = nil, checkpoint: DashboardCheckpoint? = nil, fix: RideFix? = nil, approachingStart: Bool = false) {
        self.rendered = rendered
        self.sent = sent
        self.streaming = streaming
        self.card = card
        self.approachingStart = approachingStart
        self.fix = fix
        self.preview = preview
        self.dashboard = dashboard
        self.checkpoint = checkpoint
    }
}

public enum RideEnd: Sendable {
    case stopped, timeLimit, locationDenied, locationFailure
    case renderFailure, transportFailure, receiverClosed

    public var message: String {
        switch self {
        case .stopped: "Stopped by you"
        case .timeLimit: "Ride time limit reached"
        case .locationDenied: "Location permission is unavailable"
        case .locationFailure: "Location updates failed"
        case .renderFailure: "Card rendering failed"
        case .transportFailure: "Receiver connection failed"
        case .receiverClosed: "Receiver closed or disconnected"
        }
    }
}

/// Ride state and rendering run on one queue. Transport owns its own queue.
public final class RideStream: @unchecked Sendable {
    private let queue = DispatchQueue(label: "org.opencfmoto.nav2.ride")
    private let code: String
    private let theme: CardTheme
    private let dashboardService: NWEndpoint?
    private let deadline: Date
    private var dashboardRoute: RouteModel?
    private let update: @Sendable (RideStats) -> Void
    private let completed: @Sendable (RideEnd, RideStats) -> Void
    private let frames = DashboardFrames()
    private let renderer = ProjectionRenderer()
    private var ride: RideSession?
    private var preview: CGImage?
    private var geometry: GeometrySession?
    private var transport: EasyConnectTestSession?
    private var timer: DispatchSourceTimer?
    private var counter: UInt32 = 0
    private var sent = 0
    private var streaming = false
    private var card: DashboardCard?
    private var latestFix: RideFix?
    private var cardFix: RideFix?
    private var approachingStart = false
    private var notice: RerouteNotice = .none
    private var dashboard: DashboardStatus?
    private var ending: RideEnd?
    private var finished = false
    private var lastUpdate = DispatchTime.now()
    // Retain the stream through transport shutdown, even if the view disappears.
    private var lifetime: RideStream?

    public init(route: RouteModel, code: String, deadline: Date,
                movingRoute: Bool = false,
                update: @escaping @Sendable (RideStats) -> Void,
                completed: @escaping @Sendable (RideEnd, RideStats) -> Void) throws {
        ride = movingRoute ? nil : try RideSession(route: route)
        geometry = movingRoute ? try GeometrySession(route: route) : nil
        self.code = code
        self.dashboardService = nil
        dashboardRoute = nil
        theme = .dark
        self.deadline = deadline
        self.update = update
        self.completed = completed
    }

    public init(route: RouteModel, dashboardService: NWEndpoint, deadline: Date, theme: CardTheme = .dark,
                checkpoint: DashboardCheckpoint? = nil, roadMap: RoadMap? = nil,
                update: @escaping @Sendable (RideStats) -> Void,
                completed: @escaping @Sendable (RideEnd, RideStats) -> Void) throws {
        _ = try EasyConnectTestConfiguration(dashboardService: dashboardService)
        if let checkpoint {
            geometry = try checkpoint.restoredGeometry(route: route, service: dashboardService, deadline: deadline)
            latestFix = checkpoint.fix
        } else {
            geometry = try GeometrySession(route: route, roadMap: roadMap)
        }
        ride = nil
        code = ""
        self.theme = theme
        self.dashboardService = dashboardService
        dashboardRoute = route
        self.deadline = deadline
        self.update = update
        self.completed = completed
    }

    public func start() {
        queue.async { self.begin(loopbackPorts: nil) }
    }

    @_spi(Testing) public func startLoopback(ports: [UInt16]) {
        queue.async { self.begin(loopbackPorts: ports) }
    }

    public func receive(_ fix: RideFix, course: Double? = nil) {
        queue.async {
            guard !self.finished, self.ending == nil else { return }
            let now = Date()
            guard (0...5).contains(now.timeIntervalSince(fix.timestamp)),
                  fix.accuracy.isFinite, (0...100).contains(fix.accuracy),
                  self.latestFix.map({ fix.timestamp > $0.timestamp }) ?? true else { return }
            self.latestFix = fix
            if self.geometry != nil {
                self.geometry?.receive(fix, course: course, now: now)
            } else {
                self.ride?.receive(fix, now: now)
            }
        }
    }

    /// Replaces guidance on the ride queue while retaining the transport and frame stream.
    /// Completion runs on the ride queue.
    public func replaceRoute(_ route: RouteModel, fix: RideFix, course: Double,
                             completion: @escaping @Sendable (Bool) -> Void) {
        queue.async {
            let now = Date()
            guard !self.finished, self.ending == nil, now < self.deadline,
                  self.dashboardService != nil, self.transport != nil, self.streaming,
                  let current = self.geometry, let latest = self.latestFix,
                  let candidate = current.replacement(route: route, latest: latest, fix: fix,
                                                      course: course, now: now) else {
                completion(false)
                return
            }
            self.geometry = candidate
            self.dashboardRoute = route
            self.latestFix = fix
            completion(true)
        }
    }

    public func setRerouteNotice(_ notice: RerouteNotice) {
        queue.async {
            guard !self.finished, self.ending == nil else { return }
            self.notice = notice
        }
    }

    public func stop(_ reason: RideEnd) {
        queue.async { self.end(reason) }
    }

    private var stats: RideStats {
        stats(checkpoint: nil)
    }

    private func stats(checkpoint: DashboardCheckpoint?) -> RideStats {
        RideStats(rendered: Int(counter), sent: sent, streaming: streaming, card: card, preview: preview,
                  dashboard: dashboard, checkpoint: checkpoint, fix: cardFix, approachingStart: approachingStart)
    }

    private func begin(loopbackPorts: [UInt16]?) {
        guard !finished, ending == nil, transport == nil else { return }
        lifetime = self
        guard Date() < deadline else { finish(.timeLimit); return }
        if loopbackPorts == nil && dashboardService == nil {
            guard code.utf8.count == 6,
                  code.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) }) else {
                finish(.transportFailure)
                return
            }
        }
        let config: EasyConnectTestConfiguration
        do {
            if let ports = loopbackPorts {
                config = try EasyConnectTestConfiguration(host: "127.0.0.1", ports: ports,
                                                         scope: .loopback, profile: .dashboard,
                                                         fixtureDisplay: frames, fixtureDuration: .manual)
            } else {
                let endpoint = dashboardService ?? NWEndpoint.service(name: "OpenCFMoto-NAV-" + code, type: "_easyconn._tcp",
                                                                       domain: "local.", interface: nil)
                config = try EasyConnectTestConfiguration(dashboardService: endpoint, display: frames, duration: .manual)
            }
        } catch {
            finish(.transportFailure)
            return
        }
        guard draw() else { finish(.renderFailure); return }
        let session = EasyConnectTestSession(configuration: config) { [weak self] snapshot in
            guard let self else { return }
            let sent = snapshot.sentFrames
            let streaming = snapshot.phase == .streaming && sent > 0
            let active = snapshot.active
            let status = DashboardStatus(snapshot: snapshot)
            let peerClosed = sent > 0 && (snapshot.failure == .connectionLost || snapshot.failure == .sendFailed)
            self.queue.async {
                guard !self.finished else { return }
                if self.dashboardService != nil { self.dashboard = status }
                self.sent = sent
                self.streaming = streaming
                if !active {
                    self.finish(self.ending ?? (peerClosed ? .receiverClosed : .transportFailure))
                }
            }
        }
        transport = session
        session.start()
        lastUpdate = .now()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .milliseconds(100), repeating: .milliseconds(100))
        timer.setEventHandler { [weak self] in self?.tick() }
        self.timer = timer
        timer.resume()
    }

    private func draw() -> Bool {
        guard counter < UInt32.max else { return false }
        let next = counter + 1
        let now = Date()
        do {
            let current: DashboardCard
            let buffer: CVPixelBuffer
            if let frame = geometry?.frame(at: now) {
                current = frame.card
                approachingStart = frame.approachingStart
                let result = try renderer.renderWithPreview(frame, counter: next, fullArtwork: dashboardService != nil, theme: theme, notice: notice)
                preview = result.image
                buffer = result.buffer
            } else {
                guard let snapshot = ride?.card(at: now) else { return false }
                current = snapshot
                buffer = try renderer.render(current, counter: next)
            }
            frames.offer(buffer, time: CMTime(value: Int64(next), timescale: 10),
                         layout: CaptureImageLayout(orientation: 1))
            counter = next
            card = current
            cardFix = latestFix.flatMap { fix in
                (0...10).contains(now.timeIntervalSince(fix.timestamp)) ? fix : nil
            }
            return true
        } catch {
            return false
        }
    }

    private func tick() {
        guard !finished, ending == nil else { return }
        guard Date() < deadline else { end(.timeLimit); return }
        guard draw() else { end(.renderFailure); return }
        let now = DispatchTime.now()
        if now.uptimeNanoseconds - lastUpdate.uptimeNanoseconds >= 1_000_000_000 {
            lastUpdate = now
            update(stats)
        }
    }

    private func end(_ reason: RideEnd) {
        guard !finished, ending == nil else { return }
        ending = reason
        timer?.cancel()
        timer = nil
        if let transport {
            transport.stop()
            frames.stop()
        } else {
            finish(reason)
        }
    }

    private func finish(_ reason: RideEnd) {
        guard !finished else { return }
        finished = true
        timer?.cancel()
        timer = nil
        frames.stop()
        transport = nil
        streaming = false
        let checkpoint: DashboardCheckpoint?
        switch reason {
        case .receiverClosed, .transportFailure:
            if sent > 0, let geometry, let service = dashboardService, let route = dashboardRoute {
                checkpoint = DashboardCheckpoint(geometry: geometry, service: service, deadline: deadline, route: route, fix: latestFix)
            } else {
                checkpoint = nil
            }
        default:
            checkpoint = nil
        }
        completed(reason, stats(checkpoint: checkpoint))
        lifetime = nil
    }
}

extension GeometrySession {
    /// Validate on a copy so a rejected route cannot change the active viewport or tracker.
    @_spi(Testing) public func replacement(route: RouteModel, latest: RideFix, fix: RideFix,
                                           course: Double, now: Date) -> GeometrySession? {
        guard fix == latest, (0...5).contains(now.timeIntervalSince(fix.timestamp)),
              (0...25).contains(fix.accuracy), course.isFinite else { return nil }
        var current = self
        let frame = current.frame(at: now)
        let status = frame.card.progress.status
        guard !frame.approachingStart, status == .offRoute || status == .wrongWay,
              var candidate = try? GeometrySession(route: route, roadMap: roadMap) else { return nil }
        candidate.receive(fix, course: course, now: now)
        guard candidate.frame(at: now).card.progress.status == .tracking else { return nil }
        return candidate
    }
}
