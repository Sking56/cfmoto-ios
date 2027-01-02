import Foundation
import CoreGraphics
import NavPlanning
import NavManeuvers

/// Screen coordinates are measured from the top left of the 800 × 400 frame.
public struct GeometryFrame: Sendable {
    public let card: DashboardCard
    public let history: [CGPoint]
    public let ahead: [CGPoint]
    public let metersPerPixel: Double
    public let heading: Double
    public let turn: CGPoint?

    public init(card: DashboardCard, history: [CGPoint], ahead: [CGPoint],
                metersPerPixel: Double, heading: Double, turn: CGPoint?) {
        self.card = card
        self.history = history
        self.ahead = ahead
        self.metersPerPixel = metersPerPixel
        self.heading = heading
        self.turn = turn
    }
}

/// Uses NAV-2's route match as the single source of position and maneuver progress.
public struct GeometrySession: Sendable {
    private let geometry: RouteGeometry
    private var ride: RideSession
    private var orientation = HeadingFilter()
    private var zoom = ViewportFilter()
    private var course: Double?
    private var latest: Date?
    private var heading = 0.0
    private var scale = 1.0

    public init(route: RouteModel) throws {
        geometry = try RouteGeometry(route: route)
        ride = try RideSession(route: route)
    }

    public mutating func receive(_ fix: RideFix, course: Double?, now: Date) {
        guard (0...5).contains(now.timeIntervalSince(fix.timestamp)),
              latest.map({ fix.timestamp > $0 }) ?? true else { return }
        ride.receive(fix, now: now)
        latest = fix.timestamp
        self.course = course
    }

    public mutating func frame(at now: Date) -> GeometryFrame {
        let card = ride.card(at: now)
        let progress = card.progress
        guard progress.status == .tracking else {
            return GeometryFrame(card: card, history: [], ahead: [], metersPerPixel: scale,
                                 heading: heading, turn: nil)
        }

        let position = max(0, min(geometry.length, geometry.length - progress.remaining))
        let center = geometry.coordinate(at: position)
        heading = orientation.update(course: course, speed: progress.speed,
                                     routeBearing: geometry.bearing(at: position), time: now)
        scale = zoom.update(speed: progress.speed, distanceToTurn: progress.distanceToTurn, time: now)
        let viewport = RouteViewport(center: center, heading: heading, metersPerPixel: scale)
        // Bound work on long routes. Include extra geometry for bends and hairpins.
        let reach = scale * 950
        let before = geometry.section(from: max(0, position - reach), to: position)
        let after = geometry.section(from: position, to: min(geometry.length, position + reach))
        let turn = progress.distanceToTurn <= reach
            ? viewport.project(geometry.coordinate(at: min(geometry.length, position + progress.distanceToTurn)))
            : nil
        return GeometryFrame(card: card, history: before.map(viewport.project), ahead: after.map(viewport.project),
                             metersPerPixel: scale, heading: heading, turn: turn)
    }
}
