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

public struct RideStats: Sendable {
    public let rendered: Int
    public let sent: Int
    public let streaming: Bool
    public let card: DashboardCard?
    public let preview: CGImage?

    public init(rendered: Int, sent: Int, streaming: Bool, card: DashboardCard?, preview: CGImage? = nil) {
        self.rendered = rendered
        self.sent = sent
        self.streaming = streaming
        self.card = card
        self.preview = preview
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
        theme = .dark
        self.deadline = deadline
        self.update = update
        self.completed = completed
    }

    public init(route: RouteModel, dashboardService: NWEndpoint, deadline: Date, theme: CardTheme = .dark,
                update: @escaping @Sendable (RideStats) -> Void,
                completed: @escaping @Sendable (RideEnd, RideStats) -> Void) throws {
        _ = try EasyConnectTestConfiguration(dashboardService: dashboardService)
        geometry = try GeometrySession(route: route)
        ride = nil
        code = ""
        self.theme = theme
        self.dashboardService = dashboardService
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
            if self.geometry != nil {
                self.geometry?.receive(fix, course: course, now: now)
            } else {
                self.ride?.receive(fix, now: now)
            }
        }
    }

    public func stop(_ reason: RideEnd) {
        queue.async { self.end(reason) }
    }

    private var stats: RideStats {
        RideStats(rendered: Int(counter), sent: sent, streaming: streaming, card: card, preview: preview)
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
            let peerClosed = sent > 0 && (snapshot.failure == .connectionLost || snapshot.failure == .sendFailed)
            self.queue.async {
                guard !self.finished else { return }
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
                let result = try renderer.renderWithPreview(frame, counter: next, fullArtwork: dashboardService != nil, theme: theme)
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
        completed(reason, stats)
        lifetime = nil
    }
}
