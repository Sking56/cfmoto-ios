import Dispatch
import Combine
import Foundation
import Network
#if canImport(OpenCFMotoCore)
import OpenCFMotoCore
import OpenCFMotoVideo
import OpenCFMotoIdentity
import CapturedVideo
#endif

public enum EasyConnectProfile: Sendable { case simulator, dashboard }
public enum EasyConnectTestScope: Sendable { case wifi, loopback }

public enum EasyConnectTestError: String, Error, Sendable {
    case invalidConfiguration, listenerFailed, connectionLost, unexpectedPath, localNetworkDenied
    case wakeRejected, protocolViolation, unsupportedCapture, writeQueueFull, sendFailed
    case identityFailed, encoderFailed, deadline, stopped
}

public enum MirrorDuration: Int, CaseIterable, Sendable {
    case manual = 0, one = 1, five = 5, fifteen = 15, thirty = 30
}

// Nonnegative diagnostic totals saturate rather than trapping in long sessions.
public enum SessionCount {
    public static func adding(_ lhs: Int, _ rhs: Int) -> Int {
        let (sum, overflow) = lhs.addingReportingOverflow(rhs)
        return overflow ? Int.max : sum
    }
}

// Shared only by transport attempts under one screen-sharing consent.
// Peer information stays in memory and is never part of a snapshot or report.
public final class MirrorContinuity: @unchecked Sendable {
    private let lock = NSLock()
    private var address: Data?
    private var end: DispatchTime?

    public init() {}
    func accept(_ candidate: IPv4Address) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if let address { return address == candidate.rawValue }
        address = candidate.rawValue
        return true
    }
    public var deadline: DispatchTime? {
        lock.lock(); defer { lock.unlock() }
        return end
    }
    func establish(_ proposed: DispatchTime) -> DispatchTime {
        lock.lock(); defer { lock.unlock() }
        if let end { return end }
        end = proposed
        return proposed
    }
}

public struct EasyConnectTestConfiguration: Sendable {
    public let wakeEndpoint: NWEndpoint
    public let callbackPorts: [UInt16]
    public var host: String? {
        guard case .hostPort(.ipv4(let address), _) = wakeEndpoint else { return nil }
        return address.debugDescription
    }
    public let scope: EasyConnectTestScope
    public let profile: EasyConnectProfile
    public let display: DashboardFrames?
    public let mirrorDuration: MirrorDuration?
    let continuity: MirrorContinuity?

    #if os(macOS) && SWIFT_PACKAGE
    // Internal adapter for loopback transport tests of a consented dashboard session.
    init(loopback fixture: Self, preserving source: Self) throws {
        guard fixture.scope == .loopback, fixture.profile == .dashboard,
              source.profile == .dashboard, source.display != nil else {
            throw EasyConnectTestError.invalidConfiguration
        }
        wakeEndpoint = fixture.wakeEndpoint
        callbackPorts = fixture.callbackPorts
        scope = fixture.scope
        profile = fixture.profile
        display = source.display
        mirrorDuration = source.mirrorDuration
        continuity = source.continuity
    }
    #endif

    // Patterns and default loopback runs keep their short test window.
    public func videoDeadlines(from firstFrame: DispatchTime) -> (stop: DispatchTime, drain: DispatchTime) {
        if mirrorDuration == .manual { return (.distantFuture, .distantFuture) }
        let proposed = firstFrame + .seconds(mirrorDuration.map { $0.rawValue * 60 } ?? 10)
        let stop = continuity?.establish(proposed) ?? proposed
        return (stop, stop + .seconds(5))
    }

    public init(dashboardService: NWEndpoint, display: DashboardFrames? = nil,
                duration: MirrorDuration = .manual, continuity: MirrorContinuity? = nil) throws {
        self.continuity = display == nil ? nil : continuity
        self.display = display
        mirrorDuration = display == nil ? nil : duration
        guard case .service(_, let type, let domain, _) = dashboardService,
              ["_easyconn._tcp", "_easyconn._tcp."].contains(type.lowercased()),
              ["local", "local."].contains(domain.lowercased()) else {
            throw EasyConnectTestError.invalidConfiguration
        }
        wakeEndpoint = dashboardService
        callbackPorts = [10922, 10921, 10920]
        scope = .wifi
        profile = .dashboard
    }

    public init(host: String, ports: [UInt16] = [10930, 10922, 10921, 10920],
                scope: EasyConnectTestScope = .wifi, profile: EasyConnectProfile = .simulator,
                fixtureDisplay: DashboardFrames? = nil, fixtureDuration: MirrorDuration? = nil) throws {
        guard fixtureDisplay == nil || (scope == .loopback && profile == .dashboard),
              fixtureDuration == nil || fixtureDisplay != nil else {
            throw EasyConnectTestError.invalidConfiguration
        }
        guard host.utf8.count <= 15, let address = IPv4Address(host),
              address.debugDescription == host, ports.count == 4,
              ports.allSatisfy({ $0 > 0 }), Set(ports.dropFirst()).count == 3,
              (profile == .dashboard && scope == .wifi) || Set(ports).count == 4 else {
            throw EasyConnectTestError.invalidConfiguration
        }
        let octets = Array(address.rawValue)
        let privateAddress = octets[0] == 10 || (octets[0] == 172 && (16...31).contains(octets[1])) ||
            (octets[0] == 192 && octets[1] == 168)
        guard scope == .loopback ? octets == [127, 0, 0, 1] :
                privateAddress && octets[3] != 0 && octets[3] != 255 else {
            throw EasyConnectTestError.invalidConfiguration
        }
        wakeEndpoint = .hostPort(host: .ipv4(address), port: NWEndpoint.Port(rawValue: ports[0])!)
        callbackPorts = Array(ports.dropFirst())
        self.scope = scope; self.profile = profile
        display = fixtureDisplay
        continuity = nil
        mirrorDuration = fixtureDuration
    }
}

public enum EasyConnectTestPhase: String, Sendable {
    case idle = "Idle", listening = "Listening", connecting = "Connecting"
    case negotiating = "Negotiating", streaming = "Streaming", completed = "Completed"
    case stopped = "Stopped", failed = "Failed"
    case stopping = "Stopping"
}

public struct EasyConnectTestSnapshot: Sendable {
    public var phase: EasyConnectTestPhase = .idle
    public var failedDuring: EasyConnectTestPhase?
    public var detail: String?
    public var missingSteps: [String] = []
    public var listenersReady = 0
    public var wakeProgress = "Not started"
    public var wakeReplyBytes = 0
    public var wakeAccepted = false
    public var handshakeSteps = 0
    public var handshakeTotal = HandshakeEvidence.allCases.count
    public var startChannel: String?
    public var pullChannel: String?
    public var recentPXC: [String] = []
    public var lastCommand = "—"
    public var captureRequest: CaptureRequest?
    public var format = "—"
    public var frames = 0
    public var mediaStarts = 0
    public var sentFrames = 0
    public var firstVideoWriteUptime: TimeInterval? = nil
    public private(set) var longestVideoWriteGap: TimeInterval?
    private var previousVideoWrite: TimeInterval?

    // Track completed video writes independently of UI sampling and control replies.
    mutating func recordVideoWrite(at uptime: TimeInterval) {
        if let previousVideoWrite {
            longestVideoWriteGap = max(longestVideoWriteGap ?? 0, uptime - previousVideoWrite)
        } else {
            firstVideoWriteUptime = uptime
        }
        previousVideoWrite = uptime
    }

    public var sentVideoBytes = 0
    public var queueDepth = 0
    public var peakQueueDepth = 0
    public var encoderResets = 0
    public var wakeAcceptedMS: Int?
    public var firstFrameMS: Int?
    public var lastFrameMS: Int?
    public var elapsedMS = 0
    public var waitingFor: String {
        if listenersReady < 3 { return "Callback listeners" }
        if !wakeAccepted { return wakeProgress }
        if handshakeSteps < handshakeTotal { return "Dashboard handshake" }
        if startChannel == nil { return "Video start" }
        if pullChannel == nil { return "First frame request" }
        if frames == 0 { return "First frame" }
        return "Stream completion"
    }
    public var keyframes = 0
    public var failure: EasyConnectTestError?
    public var active: Bool { [.listening, .connecting, .negotiating, .streaming, .stopping].contains(phase) }
    public init() {}
}

@MainActor
public final class EasyConnectPatternModel: ObservableObject {
    public typealias SessionFactory = (EasyConnectTestConfiguration, @escaping @Sendable (EasyConnectTestSnapshot) -> Void) -> EasyConnectTestSession
    @Published public var host = ""
    @Published public private(set) var snapshot = EasyConnectTestSnapshot()
    @Published public private(set) var running = false
    @Published private var stopping = false
    private var session: EasyConnectTestSession?
    private var generation: UInt64 = 0
    private let makeSession: SessionFactory

    public init(makeSession: @escaping SessionFactory = { EasyConnectTestSession(configuration: $0, updated: $1) }) {
        self.makeSession = makeSession
    }

    public var canStop: Bool { running && !stopping }
    public var configuration: EasyConnectTestConfiguration? {
        #if targetEnvironment(simulator)
        let scope: EasyConnectTestScope = host == "127.0.0.1" ? .loopback : .wifi
        #else
        let scope: EasyConnectTestScope = .wifi
        #endif
        return try? EasyConnectTestConfiguration(host: host, scope: scope)
    }

    public func start() {
        guard !running, let configuration else { return }
        generation &+= 1; let generation = generation
        snapshot = EasyConnectTestSnapshot(); running = true; stopping = false
        let session = makeSession(configuration) { [weak self] snapshot in
            Task { @MainActor in
                guard let self, self.generation == generation, !self.stopping || !snapshot.active else { return }
                self.snapshot = snapshot
                if !snapshot.active { self.running = false; self.stopping = false; self.session = nil }
            }
        }
        self.session = session; session.start()
    }

    public func stop() {
        guard canStop else { return }
        stopping = true; snapshot.phase = .stopping
        session?.stop()
    }
}

private struct SimulatorIdentity: ClientIdentityProvider {
    func reply(toHUID huid: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "profile": "synthetic-no-crypto", "phoneUUID": "SYNTHETIC-PHONE",
            "supportH264IFrame": true, "supportFunction": 0
        ], options: [.sortedKeys])
    }
}

final class EasyConnectPeer: @unchecked Sendable {
    let connection: NWConnection
    var decoder: StreamDecoder
    var writer: WriteQueue
    // Parallel FIFO includes the in-flight item. Control messages contribute zero.
    var videoSizes: [Int] = []
    var channel: SessionChannel?
    let wake: Bool
    var started = false
    var writeStarted: DispatchTime?

    var role: String {
        if wake { return "Wake" }
        switch channel {
        case .pxcControl: return "PXC control"
        case .pxcData: return "PXC data"
        case .mediaControl: return "Media control"
        case .mediaData: return "Media data"
        case nil: return "PXC selector"
        }
    }

    init(_ connection: NWConnection, format: WireFormat, channel: SessionChannel? = nil, wake: Bool = false) throws {
        self.connection = connection; self.channel = channel; self.wake = wake
        decoder = try StreamDecoder(format: format)
        writer = try WriteQueue(maximumWrites: channel == .mediaData ? 4 : 64,
                                maximumBytes: format == .media ? 1_048_580 : 262_144)
    }
}

// One-shot synthetic session. State/encoder ownership is serial; Stop closes admission synchronously.
public final class EasyConnectTestSession: @unchecked Sendable {
    typealias SendOperation = @Sendable (NWConnection, Data, @escaping @Sendable (NWError?) -> Void) -> Void
    let queue = DispatchQueue(label: "org.opencfmoto.easyconnect-test")
    private let admission = NSLock()
    private var stopped = false
    private var started = false
    private var complete = false
    private let configuration: EasyConnectTestConfiguration
    private let updated: @Sendable (EasyConnectTestSnapshot) -> Void
    private let sendOperation: SendOperation
    private var negotiator = Negotiator(identity: SimulatorIdentity())
    private var heartbeat: DispatchSourceTimer?
    private var ending = false
    private var nextFrame = DispatchTime.now()
    // A paced pull reserves its position on the requesting socket. Later replies
    // on that socket must follow its video, even when 114 and 112 arrive together.
    private final class PendingPull {
        let peer: EasyConnectPeer
        let generation: UInt64
        var replies: [Data] = []
        init(_ peer: EasyConnectPeer, generation: UInt64) {
            self.peer = peer
            self.generation = generation
        }
    }
    private var pendingPulls: [PendingPull] = []
    var state = SessionStateMachine()
    var peers: [EasyConnectPeer] = []
    private var listeners: [NWListener] = []
    private var resolvedPeer: IPv4Address?
    private var readyListeners: Set<Int> = []
    private var selected: Set<SessionChannel> = []
    private var pendingEvidence: Set<HandshakeEvidence> = []
    private var timer: DispatchSourceTimer?
    private var sessionStart = DispatchTime.now()
    private var sessionMS: Int {
        Int((DispatchTime.now().uptimeNanoseconds - sessionStart.uptimeNanoseconds) / 1_000_000)
    }
    var snapshot = EasyConnectTestSnapshot()
    var capture: CaptureConfiguration?
    private var encoder: H264Encoder?
    private var source: SyntheticFrameSource?
    private var displayEncoder: DashboardVideoEncoder?
    // Keep the strict nine-exchange state machine intact for the simulator.
    private var requiredSteps: [HandshakeEvidence] {
        configuration.profile == .dashboard
            ? [.pxcControl, .pxcData, .identity, .mediaControl, .captureConfiguration]
            : HandshakeEvidence.allCases
    }

    private var patternReady: Bool {
        if configuration.profile == .simulator { return state.state == .ready }
        return snapshot.wakeAccepted && requiredSteps.allSatisfy(state.evidence.contains)
    }

    private func updateProgress(_ observed: Set<HandshakeEvidence>) {
        snapshot.handshakeTotal = requiredSteps.count
        snapshot.handshakeSteps = requiredSteps.filter(observed.contains).count
    }

    private var dataStarted = false
    private var lastEncodedGeneration: UInt64?
    private var videoGeneration: UInt64 = 0

    public convenience init(configuration: EasyConnectTestConfiguration,
                            updated: @escaping @Sendable (EasyConnectTestSnapshot) -> Void) {
        self.init(configuration: configuration, updated: updated, sendOperation: { connection, bytes, completion in
            connection.send(content: bytes, completion: .contentProcessed(completion))
        })
    }

    init(configuration: EasyConnectTestConfiguration, updated: @escaping @Sendable (EasyConnectTestSnapshot) -> Void,
         sendOperation: @escaping SendOperation) {
        self.configuration = configuration; self.updated = updated; self.sendOperation = sendOperation
        if configuration.profile == .dashboard {
            // Use dashboard routing immediately. The worker installs the identity before listening.
            negotiator = Negotiator(dashboard: true)
        }
    }

    public func start() {
        configuration.display?.onStop { [weak self] in self?.stop() }
        queue.async { self.prepare() }
    }

    public func stop() {
        admission.lock(); stopped = true; admission.unlock()
        queue.async { self.finish(.stopped) }
    }

    private func live() -> Bool {
        admission.lock(); defer { admission.unlock() }; return !stopped
    }

    private func parameters() -> NWParameters {
        let parameters = NWParameters.tcp
        if configuration.scope == .wifi { parameters.requiredInterfaceType = .wifi }
        return parameters
    }

    private func prepare() {
        guard live(), !started else { return }
        sessionStart = .now()
        started = true; state.begin()
        updateProgress([])
        publish(.listening)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        let setupLimit = DispatchTime.now() + 30
        timer.schedule(deadline: min(configuration.continuity?.deadline ?? setupLimit, setupLimit))
        timer.setEventHandler { [weak self] in
            guard let self, self.live() else { return }; self.finish(.deadline)
        }
        self.timer = timer; timer.resume()
        do {
            if configuration.profile == .dashboard {
                do {
                    let version = ProcessInfo.processInfo.operatingSystemVersion
                    let metadata = try LegacyClientMetadata(phoneBrand: "Apple", phoneModel: "iPhone",
                                                            phoneOSVersion: String(version.majorVersion))
                    negotiator = Negotiator(identity: try LegacyClientIdentity(metadata: metadata), dashboard: true)
                } catch { finish(.identityFailed); return }
            }
            guard live() else { return }
            for index in 1...3 {
                let parameters = parameters()
                parameters.acceptLocalOnly = true
                parameters.requiredLocalEndpoint = .hostPort(
                    host: configuration.scope == .loopback ? .ipv4(.loopback) : .ipv4(.any),
                    port: NWEndpoint.Port(rawValue: configuration.callbackPorts[index - 1])!)
                let listener = try NWListener(using: parameters)
                listener.stateUpdateHandler = { [weak self] status in
                    guard let self, self.live() else { return }
                    switch status {
                    case .ready:
                        guard self.readyListeners.insert(index).inserted else { return }
                        self.snapshot.listenersReady = self.readyListeners.count
                        if self.readyListeners.count == 3 { self.wake() }
                        else { self.publish(.listening) }
                    case .failed(let error):
                        self.finish(.listenerFailed, detail: "Listener \(index) · " + Self.networkReason(error))
                    default: break
                    }
                }
                listener.newConnectionHandler = { [weak self] connection in
                    guard let self, self.live(), self.peers.filter({ !$0.wake }).count < 4,
                          self.accepts(connection.endpoint) else { connection.cancel(); return }
                    do {
                        let channel: SessionChannel? = index == 2 ? .mediaControl : (index == 3 ? .mediaData : nil)
                        if let channel, !self.selected.insert(channel).inserted { throw ProtocolError.wrongChannel }
                        let peer = try EasyConnectPeer(connection, format: index == 1 ? .pxc : .media, channel: channel)
                        self.attach(peer)
                    } catch { connection.cancel(); self.finish(.protocolViolation) }
                }
                listeners.append(listener); listener.start(queue: queue)
            }
        } catch { finish(.listenerFailed) }
    }

    func accepts(_ endpoint: NWEndpoint) -> Bool {
        guard case .hostPort(.ipv4(let address), _) = endpoint,
              let expected = resolvedPeer ?? configuration.host.flatMap({ IPv4Address($0) }) else { return false }
        return address.rawValue == expected.rawValue
    }

    func pinDashboardPeer(_ endpoint: NWEndpoint?) throws {
        guard case .hostPort(.ipv4(let address), let port) = endpoint,
              let candidate = try? WiFiProbeEndpoint(host: address.rawValue.map(String.init).joined(separator: "."),
                                                     port: port.rawValue),
              let validated = IPv4Address(candidate.host),
              resolvedPeer == nil || resolvedPeer?.rawValue == validated.rawValue,
              configuration.continuity?.accept(validated) != false else {
            throw EasyConnectTestError.unexpectedPath
        }
        resolvedPeer = validated
    }

    private func validPath(_ connection: NWConnection) -> Bool {
        configuration.scope == .loopback || connection.currentPath?.usesInterfaceType(.wifi) == true
    }

    private func wake() {
        guard live() else { return }
        snapshot.wakeProgress = "Opening TCP"
        publish(.connecting)
        do {
            let connection = NWConnection(to: configuration.wakeEndpoint, using: parameters())
            attach(try EasyConnectPeer(connection, format: .pxc, wake: true))
        } catch { finish(.connectionLost) }
    }

    private func attach(_ peer: EasyConnectPeer) {
        peers.append(peer)
        peer.connection.stateUpdateHandler = { [weak self] status in
            guard let self, self.live() else { return }
            switch status {
            case .ready where !peer.started:
                guard self.validPath(peer.connection) else { self.finish(.unexpectedPath); return }
                peer.started = true
                do {
                    if peer.wake {
                        if case .service = self.configuration.wakeEndpoint {
                            try self.pinDashboardPeer(peer.connection.currentPath?.remoteEndpoint)
                        }
                        self.snapshot.wakeProgress = "TCP ready"
                        self.publish(.connecting)
                        let body = Data("{\"phoneType\":\"Android\",\"packageName\":\"com.cfmoto.cfmotointernational\"}".utf8)
                        try self.send([PXCFrame(command: 0x70000010, body: body).encoded()], to: peer)
                    } else if let channel = peer.channel {
                        try self.record(channel == .mediaControl ? .mediaControl : .mediaData)
                    }
                    self.receive(peer)
                } catch { self.fail(error) }
            case .waiting where peer.connection.currentPath?.unsatisfiedReason == .localNetworkDenied:
                self.finish(.localNetworkDenied)
            case .failed(let error):
                self.finish(.connectionLost, detail: peer.role + " · " + Self.networkReason(error))
            default: break
            }
        }
        peer.connection.start(queue: queue)
    }

    private func receive(_ peer: EasyConnectPeer) {
        guard live() else { return }
        peer.connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, eof, error in
            guard let self, self.live() else { return }
            do {
                if let data {
                    if peer.wake { self.snapshot.wakeReplyBytes += data.count }
                    for frame in try peer.decoder.append(data) {
                        guard self.live() else { return }
                        try self.handle(frame, from: peer)
                    }
                }
                guard self.live() else { return }
                if let error {
                    self.finish(.connectionLost, detail: peer.role + " · " + Self.networkReason(error))
                    return
                }
                if eof {
                    try peer.decoder.finish()
                    if !peer.wake || self.state.state == .connecting {
                        self.finish(.connectionLost, detail: peer.role + " · peer closed")
                    }
                    return
                }
                self.finishIfDrained(); self.receive(peer)
            } catch { self.fail(error, peer: peer) }
        }
    }

    func handle(_ frame: WireFrame, from peer: EasyConnectPeer) throws {
        guard live() else { return }
        guard !ending else { return }
        switch frame {
        case .pxc(let request) where ![0x70000000, 0x70000001].contains(request.command):
            let code = "0x" + String(request.command, radix: 16)
            snapshot.lastCommand = "PXC " + code
            if !peer.wake && !snapshot.recentPXC.contains(code) && snapshot.recentPXC.count < 24 {
                snapshot.recentPXC.append(code)
            }
        case .media(let request) where request.command != 64: snapshot.lastCommand = "Media " + String(request.command)
        default: break
        }
        if peer.wake {
            guard case .pxc(let reply) = frame else { throw ProtocolError.wrongChannel }
            guard try Negotiator.wakeAccepted(reply) else { finish(.wakeRejected); return }
            try state.acceptWake(generation: state.generation)
            for evidence in pendingEvidence { try state.record(evidence, generation: state.generation) }
            pendingEvidence.removeAll()
            snapshot.wakeProgress = "Accepted"
            snapshot.wakeAccepted = true
            snapshot.wakeAcceptedMS = sessionMS
            updateProgress(state.evidence)
            if configuration.profile == .dashboard { startHeartbeats() }
            publish(.negotiating)
            return
        }
        if case .pxc(let request) = frame, [0x10000, 0x20000].contains(request.command) {
            guard peer.channel == nil else { throw ProtocolError.wrongChannel }
            let channel: SessionChannel = request.command == 0x10000 ? .pxcControl : .pxcData
            guard selected.insert(channel).inserted else { throw ProtocolError.wrongChannel }
            peer.channel = channel
        }
        guard let channel = peer.channel else { throw ProtocolError.wrongChannel }
        if case .media(let request) = frame, request.command == 16 {
            snapshot.captureRequest = CaptureRequest(body: request.body)
        }
        let result = try negotiator.handle(frame, on: channel)
        if let configuration = result.capture {
            let allowed = self.configuration.profile == .dashboard
                ? (320...1280).contains(configuration.width) && (160...720).contains(configuration.height)
                : configuration.width == 800 && configuration.height == 384 && configuration.framesPerSecond <= 30
            // Baseline Level 3.1 supports at most 108,000 macroblocks per second.
            let blocks = Int(configuration.width / 16) * Int(configuration.height / 16)
            guard allowed, blocks * Int(configuration.framesPerSecond) <= 108_000,
                  capture == nil || capture == configuration else {
                throw EasyConnectTestError.unsupportedCapture
            }
            snapshot.format = "\(configuration.width) × \(configuration.height) @ \(configuration.framesPerSecond)"
            capture = configuration
        }
        if result.requestsKeyframe {
            guard patternReady, let capture,
                  configuration.profile == .dashboard || peer.writer.pendingWriteCount == 0 else {
                throw SessionTransitionError.invalidTransition
            }
            if let display = configuration.display {
                guard display.active, display.hasFrame else { throw EasyConnectTestError.encoderFailed }
                if displayEncoder == nil {
                    displayEncoder = try DashboardVideoEncoder(frames: display, width: Int(capture.width),
                                                               height: Int(capture.height), fps: capture.framesPerSecond)
                }
            } else if encoder == nil {
                source = try SyntheticFrameSource(width: Int(capture.width), height: Int(capture.height), pattern: .dashboard)
                encoder = try H264Encoder(width: Int(capture.width), height: Int(capture.height), framesPerSecond: capture.framesPerSecond)
            }
            snapshot.startChannel = peer.role
            snapshot.mediaStarts = SessionCount.adding(snapshot.mediaStarts, 1)
            videoGeneration &+= 1; dataStarted = true; publish(.streaming)
        }
        let replies = try result.replies.map { try $0.encoded() }
        if !replies.isEmpty, let reserved = pendingPulls.last(where: { $0.peer === peer }) {
            guard reservedWrites(peer) + replies.count <= peer.writer.maximumWrites else {
                throw EasyConnectTestError.writeQueueFull
            }
            reserved.replies.append(contentsOf: replies)
        } else if !replies.isEmpty {
            try send(replies, to: peer)
        }
        for evidence in result.evidence { try record(evidence) }
        if result.requestsFrame {
            guard patternReady, dataStarted, let capture else {
                throw SessionTransitionError.invalidTransition
            }
            snapshot.pullChannel = peer.role
            if configuration.profile == .simulator {
                guard snapshot.frames < 12 else { throw SessionTransitionError.invalidTransition }
                try encodePull(peer, generation: videoGeneration)
            } else {
                // Reserve only requested frames. A fast peer cannot queue unlimited encode work.
                guard pendingPulls.count < 4, reservedWrites(peer) < 4 else { throw EasyConnectTestError.writeQueueFull }
                pendingPulls.append(PendingPull(peer, generation: videoGeneration))
                let when = max(nextFrame, .now())
                nextFrame = when + .nanoseconds(1_000_000_000 / Int(capture.framesPerSecond))
                queue.asyncAfter(deadline: when) { [weak self] in
                    guard let self, self.live(), !self.ending, !self.pendingPulls.isEmpty else { return }
                    let pull = self.pendingPulls.removeFirst()
                    do {
                        try self.encodePull(pull.peer, generation: pull.generation)
                        if !self.ending && !pull.replies.isEmpty { try self.send(pull.replies, to: pull.peer) }
                    } catch { self.fail(error, peer: pull.peer) }
                }
            }
        }
    }

    private func startHeartbeats() {
        let pulse = DispatchSource.makeTimerSource(queue: queue)
        pulse.schedule(deadline: .now() + 2, repeating: 2)
        pulse.setEventHandler { [weak self] in
            guard let self, self.live(), !self.ending else { return }
            // Bound even a single held completion, including control-channel writes.
            if let stalled = self.peers.first(where: { peer in
                guard let started = peer.writeStarted else { return false }
                return DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds >= 10_000_000_000
            }) {
                self.finish(.sendFailed, detail: stalled.role + " · Write stalled")
                return
            }
            if self.configuration.display != nil, let last = self.snapshot.lastFrameMS,
               self.sessionMS - last >= 10_000 {
                self.finish(.connectionLost, detail: "No video requests for 10 seconds")
                return
            }
            do {
                for peer in self.peers where peer.channel == .pxcControl || peer.channel == .pxcData {
                    try self.send([PXCFrame(command: 0x70000000).encoded()], to: peer)
                }
            } catch { self.fail(error) }
        }
        heartbeat = pulse; pulse.resume()
    }

    private func reservedWrites(_ peer: EasyConnectPeer) -> Int {
        pendingPulls.reduce(peer.writer.pendingWriteCount) {
            $0 + ($1.peer === peer ? 1 + $1.replies.count : 0)
        }
    }

    private func encodePull(_ peer: EasyConnectPeer, generation: UInt64) throws {
        let forceKeyframe = lastEncodedGeneration != generation
        guard snapshot.frames < Int.max else { throw EasyConnectTestError.encoderFailed }
        let sequence = UInt64(snapshot.frames)
        let frame: EncodedAccessUnit
        if let displayEncoder {
            guard let unit = try displayEncoder.pull(sequence: sequence, generation: generation,
                                                     keyframe: forceKeyframe) else {
                throw EasyConnectTestError.stopped
            }
            frame = unit
        } else {
            guard configuration.display == nil, let encoder, let source else { throw EasyConnectTestError.encoderFailed }
            frame = try encoder.encode(source.frame(sequence: sequence), sequence: sequence,
                                       generation: generation, forceKeyframe: forceKeyframe)
        }
        guard !forceKeyframe || frame.isKeyframe else { throw VideoError.invalidNAL }
        if let deadline = configuration.continuity?.deadline, DispatchTime.now() >= deadline {
            ending = true
            finishIfDrained()
            return
        }
        snapshot.encoderResets = displayEncoder?.resetCount ?? 0
        try send([WireFrame.rawVideo(frame.bytes).encoded()], to: peer, videoSize: frame.bytes.count)
        guard live() else { return }
        lastEncodedGeneration = generation; snapshot.frames += 1
        let queuedAt = DispatchTime.now()
        snapshot.lastFrameMS = sessionMS
        if snapshot.frames == 1 { snapshot.firstFrameMS = snapshot.lastFrameMS }
        if frame.isKeyframe { snapshot.keyframes += 1 }
        publish(.streaming)
        if configuration.profile == .dashboard && snapshot.frames == 1 && configuration.mirrorDuration != .manual {
            let deadlines = configuration.videoDeadlines(from: queuedAt)
            if configuration.display != nil { timer?.schedule(deadline: deadlines.drain) }
            queue.asyncAfter(deadline: deadlines.stop) { [weak self] in
                guard let self, self.live() else { return }
                self.ending = true
                self.finishIfDrained()
            }
        }
    }

    private func record(_ evidence: HandshakeEvidence) throws {
        if state.state == .connecting { pendingEvidence.insert(evidence) }
        else {
            try state.record(evidence, generation: state.generation)
            updateProgress(state.evidence)
            publish(snapshot.phase)
        }
    }

    private func send(_ bytes: [Data], to peer: EasyConnectPeer, videoSize: Int = 0) throws {
        guard live() else { return }
        try peer.writer.enqueue(bytes)
        peer.videoSizes.append(contentsOf: repeatElement(videoSize, count: bytes.count))
        snapshot.queueDepth += bytes.count
        snapshot.peakQueueDepth = max(snapshot.peakQueueDepth, snapshot.queueDepth)
        drain(peer)
    }

    private func drain(_ peer: EasyConnectPeer) {
        admission.lock()
        guard !stopped, let bytes = peer.writer.next() else { admission.unlock(); return }
        peer.writeStarted = .now()
        sendOperation(peer.connection, bytes) { [weak self] error in
            guard let self else { return }
            self.queue.async {
                guard self.live() else { return }
                if let error {
                    self.finish(.sendFailed, detail: peer.role + " · " + Self.networkReason(error))
                    return
                }
                peer.writeStarted = nil
                do { try peer.writer.completeWrite() }
                catch { self.finish(.sendFailed); return }
                self.snapshot.queueDepth -= 1
                let size = peer.videoSizes.removeFirst()
                if size > 0 {
                    self.snapshot.sentFrames = SessionCount.adding(self.snapshot.sentFrames, 1)
                    self.snapshot.sentVideoBytes = SessionCount.adding(self.snapshot.sentVideoBytes, size)
                    self.snapshot.recordVideoWrite(at: ProcessInfo.processInfo.systemUptime)
                    if self.snapshot.sentFrames == 1 {
                        if self.configuration.mirrorDuration == .manual {
                            // Setup must finish with a successful write, even with no ride deadline.
                            self.timer?.cancel(); self.timer = nil
                        }
                        if self.configuration.profile == .dashboard { self.publish(.streaming) }
                    }
                }
                if peer.wake && !self.snapshot.wakeAccepted {
                    self.snapshot.wakeProgress = "Sent, awaiting reply"
                    self.publish(.connecting)
                }
                self.drain(peer); self.finishIfDrained()
            }
        }
        admission.unlock()
    }

    func finishIfDrained() {
        guard live(), configuration.profile == .dashboard ? ending : snapshot.frames == 12,
              peers.allSatisfy({ $0.writer.pendingWriteCount == 0 && $0.decoder.bufferedByteCount == 0 }) else { return }
        finish(nil)
    }

    private static func networkReason(_ error: NWError) -> String {
        if case .posix(let code) = error { return "POSIX \(code.rawValue)" }
        return "Network error"
    }

    func fail(_ error: Error, peer: EasyConnectPeer? = nil) {
        let prefix = peer.map { $0.role + " · " } ?? ""
        if let request = snapshot.captureRequest,
           (error as? ProtocolError) == .unsupportedCapture || (error as? EasyConnectTestError) == .unsupportedCapture {
            let reason: String
            if let encoder = request.encoder, encoder != 0 && encoder != 2 {
                reason = "Unsupported encoder \(encoder) · H.264 required"
            } else if capture != nil {
                reason = "Capture configuration changed"
            } else {
                reason = "Unsupported video dimensions or rate"
            }
            finish(.unsupportedCapture, detail: prefix + reason)
            return
        }
        if let reason = error as? ProtocolError {
            finish(.protocolViolation, detail: prefix + String(describing: reason))
            return
        }
        if error is SessionTransitionError {
            finish(.protocolViolation, detail: prefix + "Unexpected command order")
            return
        }
        if configuration.display != nil, error is VideoError {
            finish(.encoderFailed, detail: CapturedVideoSession.encoderIssue(error))
            return
        }
        if let error = error as? EasyConnectTestError { finish(error) }
        else if error is WriteQueueError { finish(.writeQueueFull) }
        else if let reason = error as? LegacyIdentityError { finish(.identityFailed, detail: prefix + reason.rawValue) }
        else if error is VideoError { finish(.encoderFailed) }
        else { finish(.protocolViolation) }
    }

    func finish(_ error: EasyConnectTestError?, detail: String? = nil) {
        guard !complete else { return }
        complete = true
        admission.lock(); let wasStopped = stopped; stopped = true; admission.unlock()
        let error: EasyConnectTestError? = wasStopped ? .stopped : error
        if let error, error != .stopped {
            snapshot.failedDuring = snapshot.phase
            snapshot.detail = detail
            let observed = state.evidence.union(pendingEvidence)
            updateProgress(observed)
            if error == .deadline {
                snapshot.detail = "Timeout after \(sessionMS) ms · \(snapshot.waitingFor)"
            }
            snapshot.missingSteps = requiredSteps.filter { !observed.contains($0) }
                .map { String(describing: $0) }
        }
        heartbeat?.cancel(); heartbeat = nil
        timer?.cancel(); timer = nil
        for listener in listeners {
            listener.stateUpdateHandler = nil; listener.newConnectionHandler = nil; listener.cancel()
        }
        for peer in peers {
            peer.writer.close(); peer.connection.stateUpdateHandler = nil; peer.connection.cancel()
        }
        listeners.removeAll(); peers.removeAll(); selected.removeAll(); pendingEvidence.removeAll()
        pendingPulls.removeAll()
        displayEncoder?.close(); displayEncoder = nil
        encoder?.close(); encoder = nil; source = nil; dataStarted = false; state.stop()
        snapshot.failure = error
        publish(error == nil ? .completed : (error == .stopped ? .stopped : .failed))
    }

    private func publish(_ phase: EasyConnectTestPhase) {
        guard ![.listening, .connecting, .negotiating, .streaming].contains(phase) || live() else { return }
        snapshot.elapsedMS = sessionMS
        snapshot.phase = phase; updated(snapshot)
    }

    deinit {
        heartbeat?.cancel()
        timer?.cancel()
        for listener in listeners {
            listener.stateUpdateHandler = nil; listener.newConnectionHandler = nil; listener.cancel()
        }
        for peer in peers { peer.connection.stateUpdateHandler = nil; peer.connection.cancel() }
        displayEncoder?.close()
        encoder?.close()
    }
}
