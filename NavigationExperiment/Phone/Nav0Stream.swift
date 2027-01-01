import CapturedVideo
import CoreMedia
import EasyConnectTransport
import Foundation
import Nav0Kit
import Network

enum Nav0End: Sendable {
    case stopped, timeLimit, locationDenied, locationFailure, renderFailure, transportFailure, receiverClosed

    var message: String {
        switch self {
        case .stopped: "Stopped by you"
        case .timeLimit: "Test time limit reached"
        case .locationDenied: "Location permission is unavailable"
        case .locationFailure: "Location updates failed"
        case .renderFailure: "Card rendering failed"
        case .transportFailure: "Receiver connection failed or closed"
        case .receiverClosed: "Receiver closed or disconnected"
        }
    }
}

struct Nav0StreamStats: Sendable {
    let rendered: Int
    let sent: Int
    let streaming: Bool
}

// Transport publishes on its own queue. Keep only the latest counters.
private final class SnapshotSlot: @unchecked Sendable {
    private let lock = NSLock()
    private var sent = 0
    private var streaming = false

    func store(_ snapshot: EasyConnectTestSnapshot) {
        lock.lock()
        sent = snapshot.sentFrames
        streaming = snapshot.phase == .streaming && snapshot.sentFrames > 0
        lock.unlock()
    }

    func read(rendered: Int) -> Nav0StreamStats {
        lock.lock()
        defer { lock.unlock() }
        return Nav0StreamStats(rendered: rendered, sent: sent, streaming: streaming)
    }
}

// All mutable stream state is owned by queue. Only the latest aggregate is sent to the UI.
final class Nav0Stream: @unchecked Sendable {
    private let queue = DispatchQueue(label: "org.opencfmoto.nav0.render")
    private let slot = SnapshotSlot()
    private let code: String
    private let deadline: Date
    private let update: @Sendable (Nav0StreamStats) -> Void
    private let completed: @Sendable (Nav0End, Nav0StreamStats) -> Void
    private let frames = DashboardFrames()
    private let renderer = NavigationCardRenderer()
    private var session: EasyConnectTestSession?
    private var timer: DispatchSourceTimer?
    private var counter: UInt32 = 0
    private var progress = 0
    private var ending: Nav0End?
    private var finished = false

    init(code: String, deadline: Date, update: @escaping @Sendable (Nav0StreamStats) -> Void,
         completed: @escaping @Sendable (Nav0End, Nav0StreamStats) -> Void) {
        self.code = code
        self.deadline = deadline
        self.update = update
        self.completed = completed
    }

    func start() { queue.async { self.begin() } }

    func setProgress(_ meters: Int) {
        queue.async { self.progress = max(0, meters) }
    }

    func stop(_ reason: Nav0End) {
        queue.async { self.end(reason) }
    }

    private func begin() {
        guard !finished, ending == nil else { return }
        let endpoint = NWEndpoint.service(name: "OpenCFMoto-NAV-" + code, type: "_easyconn._tcp",
                                          domain: "local.", interface: nil)
        let config: EasyConnectTestConfiguration
        do {
            config = try EasyConnectTestConfiguration(dashboardService: endpoint, display: frames, duration: .manual)
        } catch {
            finish(.transportFailure)
            return
        }
        guard draw() else { finish(.renderFailure); return }
        let session = EasyConnectTestSession(configuration: config) { [weak self] snapshot in
            guard let self else { return }
            self.slot.store(snapshot)
            if !snapshot.active {
                self.queue.async { [weak self] in
                    guard let self else { return }
                    let peerClosed = snapshot.sentFrames > 0 &&
                        (snapshot.failure == .connectionLost || snapshot.failure == .sendFailed)
                    self.finish(self.ending ?? (peerClosed ? .receiverClosed : .transportFailure))
                }
            }
        }
        self.session = session
        session.start()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .milliseconds(100), repeating: .milliseconds(100))
        timer.setEventHandler { [weak self] in self?.tick() }
        self.timer = timer
        timer.resume()
        update(slot.read(rendered: Int(counter)))
    }

    private func draw() -> Bool {
        guard counter < UInt32.max else { return false }
        let next = counter + 1
        do {
            let buffer = try renderer.render(counter: next, progress: progress)
            frames.offer(buffer, time: CMTime(value: Int64(next), timescale: 10),
                         layout: CaptureImageLayout(orientation: 1))
            counter = next
            return true
        } catch { return false }
    }

    private func tick() {
        guard !finished, ending == nil else { return }
        guard Date() < deadline else { end(.timeLimit); return }
        guard draw() else { end(.renderFailure); return }
        if counter.isMultiple(of: 10) { update(slot.read(rendered: Int(counter))) }
    }

    private func end(_ reason: Nav0End) {
        guard !finished, ending == nil else { return }
        ending = reason
        timer?.cancel()
        timer = nil
        if let session {
            session.stop()
            frames.stop()
        } else {
            finish(reason)
        }
    }

    private func finish(_ reason: Nav0End) {
        guard !finished else { return }
        finished = true
        timer?.cancel()
        timer = nil
        frames.stop()
        session = nil
        completed(reason, slot.read(rendered: Int(counter)))
    }
}
