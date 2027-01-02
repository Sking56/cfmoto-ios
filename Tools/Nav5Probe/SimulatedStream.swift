import CoreGraphics
import Foundation
import NavGeometry
import NavManeuvers
import NavPlanning
@_spi(Testing) import NavProjection

/// In-memory stream using the same geometry and artwork pipeline as the ride stream.
final class SimulatedStream: ReroutingStream, @unchecked Sendable {
    private enum Failure: Error {
        case unexpectedImageSize
    }

    private let lock = NSLock()
    private let renderer = GeometryRenderer()
    private var geometry: GeometrySession
    private var route: RouteModel
    private var notice: RerouteNotice = .none
    private var recordedNotices: [RerouteNotice] = []
    private var replacementAttempts = 0
    private var clock: Date?
    private var receivedFix: RideFix?

    init(route: RouteModel) throws {
        geometry = try GeometrySession(route: route)
        self.route = route
    }

    var activeRoute: RouteModel { lock.withLock { route } }
    var notices: [RerouteNotice] { lock.withLock { recordedNotices } }
    var attempts: Int { lock.withLock { replacementAttempts } }

    func tick(fix: RideFix?, course: Double?, now: Date) throws -> GeometryFrame {
        try lock.withLock {
            if let fix, (0...5).contains(now.timeIntervalSince(fix.timestamp)),
               fix.accuracy.isFinite, (0...100).contains(fix.accuracy),
               receivedFix.map({ fix.timestamp > $0.timestamp }) ?? true {
                geometry.receive(fix, course: course.flatMap { $0.isFinite ? $0 : nil }, now: now)
                receivedFix = fix
            }
            let frame = geometry.frame(at: now)
            clock = now
            let image = try renderer.render(frame, theme: .dark, units: .imperial, notice: notice)
            guard image.width == 800, image.height == 400 else {
                throw Failure.unexpectedImageSize
            }
            return frame
        }
    }

    func setRerouteNotice(_ notice: RerouteNotice) {
        lock.withLock {
            self.notice = notice
            recordedNotices.append(notice)
        }
    }

    func replaceRoute(_ route: RouteModel, fix: RideFix, course: Double,
                      completion: @escaping @Sendable (Bool) -> Void) {
        let accepted = lock.withLock {
            replacementAttempts += 1
            guard let now = clock, let latest = receivedFix,
                  let candidate = geometry.replacement(route: route, latest: latest, fix: fix,
                                                       course: course, now: now) else { return false }
            geometry = candidate
            self.route = route
            return true
        }
        completion(accepted)
    }
}
