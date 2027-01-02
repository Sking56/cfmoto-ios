import Foundation
import CoreGraphics
import NavPlanning
import NavManeuvers

/// Screen coordinates are measured from the top left of the 800 × 400 frame.
public struct GeometryFrame: Sendable {
    public let card: DashboardCard
    public let followingManeuver: Maneuver?
    public let followingDistance: Double?
    public let history: [CGPoint]
    public let ahead: [CGPoint]
    public let metersPerPixel: Double
    public let heading: Double
    public let turn: CGPoint?
    public let roads: [ProjectedRoad]
    public let areas: [ProjectedArea]
    public let vectorAttribution: Bool
    public let approachingStart: Bool
    public let mapOnly: Bool

    public init(card: DashboardCard, history: [CGPoint], ahead: [CGPoint],
                metersPerPixel: Double, heading: Double, turn: CGPoint?, approachingStart: Bool = false,
                roads: [ProjectedRoad] = [], areas: [ProjectedArea] = [], vectorAttribution: Bool = false,
                followingManeuver: Maneuver? = nil, followingDistance: Double? = nil, mapOnly: Bool = false) {
        self.followingManeuver = followingManeuver
        self.followingDistance = followingDistance
        self.roads = roads
        self.areas = areas
        self.vectorAttribution = vectorAttribution
        self.card = card
        self.history = history
        self.ahead = ahead
        self.metersPerPixel = metersPerPixel
        self.heading = heading
        self.turn = turn
        self.approachingStart = approachingStart
        self.mapOnly = mapOnly
    }
}

/// Uses NAV-2's route match as the single source of position and maneuver progress.
public struct GeometrySession: Sendable {
    public private(set) var roadMap: RoadMap?
    private var cachedStreets: (viewport: RouteViewport, roads: [ProjectedRoad], areas: [ProjectedArea])?

    public mutating func updateRoadMap(_ map: RoadMap?) {
        roadMap = map
        cachedStreets = nil
    }
    private let geometry: RouteGeometry
    private var ride: RideSession
    private var orientation = HeadingFilter()
    private var zoom = ViewportFilter()
    private var camera = CameraMotion()
    private var displayedStep: Int?
    private var following: (maneuver: Maneuver, gap: Double)?
    private var course: Double?
    private var latest: Date?
    private var coordinate: RouteCoordinate?
    private var entry = RouteEntryGuard()
    private var approachingStart = false
    private var heading = 0.0
    private var scale = 1.0

    public init(route: RouteModel, roadMap: RoadMap? = nil) throws {
        self.roadMap = roadMap
        geometry = try RouteGeometry(route: route)
        ride = try RideSession(route: route)
    }

    public mutating func receive(_ fix: RideFix, course: Double?, now: Date) {
        guard (0...5).contains(now.timeIntervalSince(fix.timestamp)),
              latest.map({ fix.timestamp > $0 }) ?? true else { return }
        ride.receive(fix, now: now)
        coordinate = fix.coordinate
        approachingStart = entry.update(status: ride.card(at: now).progress.status,
                                        fix: fix, start: geometry.coordinate(at: 0))
        latest = fix.timestamp
        self.course = course
    }

    public mutating func frame(at now: Date) -> GeometryFrame {
        let card = ride.card(at: now)
        let progress = card.progress
        let deviating = progress.status == .offRoute || progress.status == .wrongWay
        guard progress.status == .tracking || deviating else {
            camera.reset()
            displayedStep = nil
            return GeometryFrame(card: card, history: [], ahead: [], metersPerPixel: scale,
                                 heading: heading, turn: nil,
                                 vectorAttribution: roadMap?.vectorAttribution ?? false)
        }

        let matched = max(0, min(geometry.length, geometry.length - progress.remaining))
        if displayedStep != progress.stepIndex || deviating {
            camera.reset()
            displayedStep = deviating ? nil : progress.stepIndex
            following = deviating ? nil : ride.followingManeuver(after: progress.stepIndex)
        }
        // Only the camera eases. The countdown, instruction and geographic
        // position of the turn use the latest accepted match.
        let position = deviating ? matched : camera.update(position: matched, speed: progress.speed,
                                                           fixTime: latest ?? now, now: now)
        let anchor = geometry.coordinate(at: position)
        // Show the GPS position relative to the planned line instead of snapping back onto it.
        let center = deviating ? coordinate ?? anchor : anchor
        heading = orientation.update(course: course, speed: progress.speed,
                                     routeBearing: geometry.bearing(at: position), time: now)
        scale = zoom.update(speed: progress.speed, distanceToTurn: progress.distanceToTurn, time: now,
                            kind: deviating ? nil : card.maneuver.kind, followingDistance: following?.gap)
        if deviating {
            // Fit the last matched route point within the asymmetric map area around the vehicle.
            let point = RouteViewport(center: center, heading: heading, metersPerPixel: 1).project(anchor)
            let vertical = point.y < 259 ? (259 - point.y) / 145 : (point.y - 259) / 58
            scale = max(scale, abs(point.x - 400) / 355, vertical)
        }
        let viewport = RouteViewport(center: center, heading: heading, metersPerPixel: scale)
        // Bound work on long routes. Include extra geometry for bends and hairpins.
        let reach = scale * 950
        let before = geometry.section(from: max(0, position - reach), to: position)
        let after = geometry.section(from: position, to: min(geometry.length, position + reach))
        let turn = !deviating && progress.distanceToTurn <= reach
            ? viewport.project(geometry.coordinate(at: min(geometry.length, matched + progress.distanceToTurn)))
            : nil
        if let roadMap, cachedStreets?.viewport != viewport {
            cachedStreets = (viewport, roadMap.visible(in: viewport), roadMap.areas(in: viewport))
        }
        return GeometryFrame(card: card, history: before.map(viewport.project), ahead: after.map(viewport.project),
                             metersPerPixel: scale, heading: heading, turn: turn, approachingStart: approachingStart,
                             roads: cachedStreets?.roads ?? [], areas: cachedStreets?.areas ?? [],
                             vectorAttribution: roadMap?.vectorAttribution ?? false,
                             followingManeuver: following?.maneuver, followingDistance: following?.gap)
    }
}
