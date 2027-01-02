import Foundation
import NavPlanning
import NavManeuvers

/// A location-centered map session with no route or maneuver state.
public struct FreeDriveSession: Sendable {
    private static let maximumFixAge: TimeInterval = 5
    private static let locationWarningAge: TimeInterval = 10
    private var fix: RideFix?
    private var course: Double?
    private var orientation = HeadingFilter()
    private var zoom = ViewportFilter()
    private var heading = 0.0
    private var scale = 1.0
    private var streets: (viewport: RouteViewport, roads: [ProjectedRoad], areas: [ProjectedArea])?
    private var roadMap: RoadMap?

    public init(roadMap: RoadMap? = nil) {
        self.roadMap = roadMap
    }

    public mutating func updateRoadMap(_ map: RoadMap?) {
        roadMap = map
        streets = nil
    }

    public mutating func receive(_ fix: RideFix, course: Double?, now: Date) {
        guard (0...Self.maximumFixAge).contains(now.timeIntervalSince(fix.timestamp)),
              fix.accuracy.isFinite, (0...100).contains(fix.accuracy),
              self.fix.map({ fix.timestamp > $0.timestamp }) ?? true else { return }
        self.fix = fix
        self.course = course.flatMap { $0.isFinite && (0..<360).contains($0) ? $0 : nil }
    }

    public mutating func frame(at now: Date) -> GeometryFrame {
        let usable = fix.flatMap { (0...Self.locationWarningAge).contains(now.timeIntervalSince($0.timestamp)) ? $0 : nil }
        let speed = usable?.speed.flatMap { $0.isFinite && (0...70).contains($0) ? $0 : nil }
        let status: RideStatus = usable == nil ? .uncertain : .tracking
        let card = DashboardCard(maneuver: Maneuver(kind: .unknown, road: nil, instruction: "Free drive"),
                                 progress: RideProgress(status: status, stepIndex: 0, distanceToTurn: 0,
                                                        remaining: 0, secondsRemaining: 0, speed: speed),
                                 arrival: now)
        guard let usable else {
            streets = nil
            return GeometryFrame(card: card, history: [], ahead: [], metersPerPixel: scale, heading: heading,
                                 turn: nil, vectorAttribution: roadMap?.vectorAttribution ?? false, mapOnly: true)
        }
        heading = orientation.update(course: course, speed: speed, routeBearing: heading, time: now)
        scale = max(0.8, zoom.update(speed: speed, distanceToTurn: 10_000, time: now))
        let viewport = RouteViewport(center: usable.coordinate, heading: heading, metersPerPixel: scale)
        if let roadMap, streets?.viewport != viewport {
            streets = (viewport, roadMap.visible(in: viewport), roadMap.areas(in: viewport, fullScreen: true))
        }
        return GeometryFrame(card: card, history: [], ahead: [], metersPerPixel: scale, heading: heading,
                             turn: nil, roads: streets?.roads ?? [], areas: streets?.areas ?? [],
                             vectorAttribution: roadMap?.vectorAttribution ?? false, mapOnly: true)
    }
}
