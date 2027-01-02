import Foundation
import CoreMedia
import CoreVideo
import CoreGraphics
import Network
import CapturedVideo
import OpenCFMotoVideo
import EasyConnectTransport
import NavPlanning
import NavManeuvers
import NavGeometry

public typealias DashboardRoadMap = RoadMap

/// Whitelisted encoder evidence. Arbitrary transport detail is never retained.
public enum EncoderDiagnosticDetail: Sendable, Equatable {
    public enum Reason: String, Sendable {
        case invalidConfiguration = "invalid configuration"
        case invalidFrame = "invalid frame"
        case invalidData = "invalid encoded data"
        case sizeLimit = "frame size limit"
        case missingOutput = "missing output"
        case droppedFrame = "frame dropped"
        case unknown = "unknown error"
    }

    case operation(VideoOperation, Int32)
    case framework(Int32)
    case reason(Reason)

    public var display: String {
        switch self {
        case .operation(let operation, let code): "\(operation.rawValue) · OSStatus \(code)"
        case .framework(let code): "Framework · OSStatus \(code)"
        case .reason(let reason): reason.rawValue
        }
    }

    fileprivate init?(detail: String) {
        let prefix = "Capture encoder stopped ("
        guard detail.utf8.count <= 96, detail.hasPrefix(prefix), detail.hasSuffix(")") else { return nil }
        let value = String(detail.dropFirst(prefix.count).dropLast())
        if let reason = Reason(rawValue: value) {
            self = .reason(reason)
            return
        }
        let parts = value.components(separatedBy: " error ")
        guard parts.count == 2, let code = Int32(parts[1]), String(code) == parts[1] else { return nil }
        if parts[0] == "framework" {
            self = .framework(code)
            return
        }
        let operations: [VideoOperation] = [.create, .property, .prepare, .submit, .callback,
                                            .completeFrames, .sampleCopy, .parameterSets]
        guard let operation = operations.first(where: { $0.rawValue == parts[0] }) else { return nil }
        self = .operation(operation, code)
    }
}

/// A privacy-safe projection of transport evidence. No peer or protocol payloads are retained.
public struct DashboardStatus: Sendable {
    public let wakeAccepted: Bool
    public let handshakeSteps: Int
    public let handshakeTotal: Int
    public let videoStarted: Bool
    public let videoPulled: Bool
    public let firstFrameMS: Int?
    public let longestVideoWriteGap: TimeInterval?
    public let encoderResets: Int
    public let failure: EasyConnectTestError?
    public let encoderDetail: EncoderDiagnosticDetail?
    public let phase: EasyConnectTestPhase
    public let failedDuring: EasyConnectTestPhase?

    public init(snapshot: EasyConnectTestSnapshot) {
        wakeAccepted = snapshot.wakeAccepted
        handshakeSteps = snapshot.handshakeSteps
        handshakeTotal = snapshot.handshakeTotal
        videoStarted = snapshot.startChannel != nil
        videoPulled = snapshot.pullChannel != nil
        firstFrameMS = snapshot.firstFrameMS
        longestVideoWriteGap = snapshot.longestVideoWriteGap
        encoderResets = snapshot.encoderResets
        failure = snapshot.failure == .stopped ? nil : snapshot.failure
        encoderDetail = snapshot.failure == .encoderFailed
            ? snapshot.detail.flatMap { EncoderDiagnosticDetail(detail: $0) } : nil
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

/// Counts eligible dashboard artwork redraws during one stream attempt.
public struct MapFrameCounts: Sendable {
    public private(set) var detailed = 0
    public private(set) var routeOnly = 0
    public private(set) var restorations = 0
    private var sawDetail = false
    private var lostDetail = false

    public init() {}

    mutating func record(_ frame: GeometryFrame) {
        switch frame.card.progress.status {
        case .tracking, .offRoute, .wrongWay: break
        default: return
        }
        if !frame.roads.isEmpty || !frame.areas.isEmpty {
            detailed += 1
            if lostDetail {
                restorations += 1
                lostDetail = false
            }
            sawDetail = true
        } else {
            routeOnly += 1
            if sawDetail { lostDetail = true }
        }
    }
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
    public let mapOnly: Bool
    public let mapFrames: MapFrameCounts

    public init(rendered: Int, sent: Int, streaming: Bool, card: DashboardCard?, preview: CGImage? = nil,
                dashboard: DashboardStatus? = nil, checkpoint: DashboardCheckpoint? = nil, fix: RideFix? = nil, approachingStart: Bool = false,
                mapFrames: MapFrameCounts = MapFrameCounts(), mapOnly: Bool = false) {
        self.mapOnly = mapOnly
        self.rendered = rendered
        self.sent = sent
        self.streaming = streaming
        self.card = card
        self.approachingStart = approachingStart
        self.fix = fix
        self.preview = preview
        self.dashboard = dashboard
        self.checkpoint = checkpoint
        self.mapFrames = mapFrames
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

/// Exact artwork inputs for dashboard reuse. Time is evaluated by GeometrySession
/// before comparison, so location expiry and filter animation still advance.
struct DashboardFrameKey: Equatable {
    private let card: DashboardCard
    private let mapOnly: Bool
    private let followingManeuver: Maneuver?
    private let followingDistance: Double?
    private let history: [CGPoint]
    private let ahead: [CGPoint]
    private let scale: Double
    private let heading: Double
    private let turn: CGPoint?
    private let approachingStart: Bool
    private let roads: [Road]
    private let vectorAttribution: Bool
    private let areas: [Area]

    private struct Area: Equatable {
        let rings: [[CGPoint]]
        let kind: AreaKind
    }
    private let notice: RerouteNotice

    private struct Road: Equatable {
        let points: [CGPoint]
        let name: String?
        let kind: String
    }

    init(frame: GeometryFrame, notice: RerouteNotice) {
        // Only tracking draws an ETA, at minute precision.
        let input = frame.card
        let seconds = input.arrival.timeIntervalSince1970
        let eta = !frame.mapOnly && input.progress.status == .tracking && seconds.isFinite
            ? Date(timeIntervalSince1970: floor(seconds / 60) * 60) : .distantPast
        card = DashboardCard(maneuver: input.maneuver, progress: input.progress, arrival: eta)
        mapOnly = frame.mapOnly
        followingManeuver = frame.followingManeuver
        followingDistance = frame.followingDistance
        history = frame.history
        ahead = frame.ahead
        scale = frame.metersPerPixel
        heading = frame.heading
        turn = frame.turn
        approachingStart = frame.approachingStart
        vectorAttribution = frame.vectorAttribution
        areas = frame.areas.map { Area(rings: $0.rings, kind: $0.kind) }
        roads = frame.roads.map { Road(points: $0.points, name: $0.name, kind: $0.kind.rawValue) }
        self.notice = notice
    }
}

/// Limits expensive dashboard projection work while the transport still receives a frame every tick.
/// Target 200 ms in motion and 500 ms at rest, with early refresh on input changes.
struct DashboardCadence {
    private var sampledAt: Date?
    private var fix: RideFix?
    private var course: Double?
    private var expired = false

    private func isExpired(_ fix: RideFix?, at now: Date) -> Bool {
        guard let fix else { return true }
        return !(0...10).contains(now.timeIntervalSince(fix.timestamp))
    }

    private func distance(_ a: RouteCoordinate, _ b: RouteCoordinate) -> Double {
        let radians = Double.pi / 180
        let lat = (b.latitude - a.latitude) * radians
        let lon = (b.longitude - a.longitude) * radians
        let h = pow(sin(lat / 2), 2) + cos(a.latitude * radians) * cos(b.latitude * radians) * pow(sin(lon / 2), 2)
        return 12_742_000 * asin(sqrt(min(1, max(0, h))))
    }

    func shouldSample(at now: Date, fix next: RideFix?, course nextCourse: Double?) -> Bool {
        guard let sampledAt else { return true }
        let elapsed = now.timeIntervalSince(sampledAt)
        guard elapsed.isFinite, elapsed >= 0 else { return true }
        if isExpired(next, at: now) != expired || nextCourse != course { return true }
        if (fix == nil) != (next == nil) { return true }
        if let fix, let next, fix != next {
            // Surface speed and accuracy changes promptly, including a stop.
            if fix.speed != next.speed || fix.accuracy != next.accuracy { return true }
            if distance(fix.coordinate, next.coordinate) >= 2 { return elapsed >= 0.2 }
        }
        let moving = (next?.speed ?? 0) > 1
        return elapsed >= (moving ? 0.2 : 0.5)
    }

    mutating func sampled(at now: Date, fix: RideFix?, course: Double?) {
        sampledAt = now
        self.fix = fix
        self.course = course
        expired = isExpired(fix, at: now)
    }
}

/// Ride state and rendering run on one queue. Transport owns its own queue.
public final class RideStream: @unchecked Sendable {
    private let queue = DispatchQueue(label: "org.opencfmoto.nav2.ride")
    private let code: String
    private var theme: CardTheme
    private var preferences: RiderPreferences?
    private var onArrival: (@Sendable () -> Void)?
    private var freeDrive: FreeDriveSession?
    private var currentMap: RoadMap?
    private let dashboardService: NWEndpoint?
    private let deadline: Date
    private var dashboardRoute: RouteModel?
    private let update: @Sendable (RideStats) -> Void
    private let completed: @Sendable (RideEnd, RideStats) -> Void
    private let frames = DashboardFrames()
    private let renderer = ProjectionRenderer()
    // Published pixel buffers are immutable after rendering. The mailbox and encoder
    // retain their own references, so a cached buffer is never redrawn in place.
    private var dashboardCache: (key: DashboardFrameKey, buffer: CVPixelBuffer, image: CGImage, notice: RerouteNotice)?
    private var dashboardFrame: GeometryFrame?
    private var dashboardFrameFix: RideFix?
    private var cadence = DashboardCadence()
    private var latestCourse: Double?
    private var offerSequence: Int64 = 0
    private var ride: RideSession?
    private var preview: CGImage?
    private var geometry: GeometrySession?
    private var transport: EasyConnectTestSession?
    private var timer: DispatchSourceTimer?
    private var counter: UInt32 = 0
    private var mapFrames = MapFrameCounts()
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

    public init(route: RouteModel?, dashboardService: NWEndpoint, deadline: Date, theme: CardTheme = .dark,
                checkpoint: DashboardCheckpoint? = nil, roadMap: RoadMap? = nil,
                preferences: RiderPreferences? = nil, onArrival: (@Sendable () -> Void)? = nil,
                update: @escaping @Sendable (RideStats) -> Void,
                completed: @escaping @Sendable (RideEnd, RideStats) -> Void) throws {
        _ = try EasyConnectTestConfiguration(dashboardService: dashboardService)
        self.preferences = preferences
        self.onArrival = onArrival
        currentMap = roadMap
        if let checkpoint {
            guard let route else { throw EasyConnectTestError.invalidConfiguration }
            geometry = try checkpoint.restoredGeometry(route: route, service: dashboardService, deadline: deadline)
            if let roadMap { geometry?.updateRoadMap(roadMap) }
            latestFix = checkpoint.fix
        } else if let route {
            geometry = try GeometrySession(route: route, roadMap: roadMap)
        } else {
            freeDrive = FreeDriveSession(roadMap: roadMap)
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
            self.latestCourse = course.flatMap { $0.isFinite ? $0 : nil }
            if self.freeDrive != nil {
                self.freeDrive?.receive(fix, course: course, now: now)
            } else if self.geometry != nil {
                self.geometry?.receive(fix, course: course, now: now)
            } else {
                self.ride?.receive(fix, now: now)
            }
        }
    }

    /// Change only the navigation layer. Preserve the dashboard transport,
    /// current map, frame sequence and the original session deadline.
    public func setGuidance(_ route: RouteModel?, completion: @escaping @Sendable (Bool) -> Void) {
        queue.async {
            let now = Date()
            guard self.dashboardService != nil, self.transport != nil, !self.finished,
                  self.ending == nil, now < self.deadline else { completion(false); return }
            do {
                try self.switchMode(to: route, now: now)
                completion(true)
            } catch { completion(false) }
        }
    }

    private func switchMode(to route: RouteModel?, now: Date) throws {
        let next = try route.map { try GeometrySession(route: $0, roadMap: currentMap) }
        geometry = next
        dashboardRoute = route
        freeDrive = route == nil ? FreeDriveSession(roadMap: currentMap) : nil
        if let latestFix {
            geometry?.receive(latestFix, course: latestCourse, now: now)
            freeDrive?.receive(latestFix, course: latestCourse, now: now)
        }
        notice = .none
        card = nil
        cardFix = nil
        preview = nil
        invalidateDashboardFrame()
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
            self.invalidateDashboardFrame()
            self.dashboardRoute = route
            self.latestFix = fix
            completion(true)
        }
    }

    public func updateRoadMap(_ map: RoadMap?) {
        queue.async {
            guard !self.finished, self.ending == nil else { return }
            self.currentMap = map
            self.freeDrive?.updateRoadMap(map)
            self.geometry?.updateRoadMap(map)
            self.invalidateDashboardFrame()
        }
    }

    public func setRerouteNotice(_ notice: RerouteNotice) {
        queue.async {
            guard !self.finished, self.ending == nil else { return }
            if self.freeDrive == nil { self.notice = notice }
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
                  dashboard: dashboard, checkpoint: checkpoint, fix: cardFix, approachingStart: approachingStart,
                  mapFrames: mapFrames, mapOnly: freeDrive != nil)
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

    /// Call on the ride queue whenever the active route or road map is replaced.
    private func invalidateDashboardFrame() {
        dashboardCache = nil
        dashboardFrame = nil
        dashboardFrameFix = nil
        cadence = DashboardCadence()
    }

    private func draw() -> Bool {
        let now = Date()
        do {
            let current: DashboardCard
            if dashboardService != nil {
                if let preferences {
                    let colors = preferences.colors(at: now, coordinate: latestFix?.coordinate)
                    if colors != theme { theme = colors; dashboardCache = nil }
                }
                var sampled = false
                if dashboardFrame == nil || cadence.shouldSample(at: now, fix: latestFix, course: latestCourse) {
                    if let frame = geometry?.frame(at: now) {
                        if frame.card.progress.status == .arrived && preferences != nil {
                            try switchMode(to: nil, now: now)
                            dashboardFrame = freeDrive?.frame(at: now)
                            onArrival?()
                        } else {
                            dashboardFrame = frame
                        }
                    } else {
                        dashboardFrame = freeDrive?.frame(at: now)
                    }
                    dashboardFrameFix = latestFix
                    cadence.sampled(at: now, fix: latestFix, course: latestCourse)
                    sampled = true
                }
                guard let frame = dashboardFrame else { return false }
                current = frame.card
                approachingStart = frame.approachingStart
                let buffer: CVPixelBuffer
                if let cached = dashboardCache, cached.notice == notice,
                   !sampled || cached.key == DashboardFrameKey(frame: frame, notice: notice) {
                    buffer = cached.buffer
                    preview = cached.image
                } else {
                    guard counter < UInt32.max else { return false }
                    let next = counter + 1
                    let result = try renderer.renderWithPreview(frame, counter: next, fullArtwork: true,
                                                                theme: theme, notice: notice,
                                                                units: preferences?.units ?? .imperial)
                    mapFrames.record(frame)
                    buffer = result.buffer
                    preview = result.image
                    dashboardCache = (DashboardFrameKey(frame: frame, notice: notice), buffer, result.image, notice)
                    counter = next
                }
                // Offer on every 100 ms tick, even when the artwork is unchanged.
                guard offerSequence < Int64.max else { return false }
                offerSequence += 1
                frames.offer(buffer, time: CMTime(value: offerSequence, timescale: 10),
                             layout: CaptureImageLayout(orientation: 1))
            } else if let frame = geometry?.frame(at: now) {
                current = frame.card
                approachingStart = frame.approachingStart
                guard counter < UInt32.max else { return false }
                let next = counter + 1
                let result = try renderer.renderWithPreview(frame, counter: next, theme: theme, notice: notice)
                preview = result.image
                frames.offer(result.buffer, time: CMTime(value: Int64(next), timescale: 10),
                             layout: CaptureImageLayout(orientation: 1))
                counter = next
            } else {
                guard counter < UInt32.max, let snapshot = ride?.card(at: now) else { return false }
                current = snapshot
                let next = counter + 1
                let buffer = try renderer.render(current, counter: next)
                frames.offer(buffer, time: CMTime(value: Int64(next), timescale: 10),
                             layout: CaptureImageLayout(orientation: 1))
                counter = next
            }
            card = current
            // Keep the rerouting detector's fix paired with the displayed guidance.
            let displayedFix = dashboardService == nil ? latestFix : dashboardFrameFix
            cardFix = displayedFix.flatMap { fix in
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
