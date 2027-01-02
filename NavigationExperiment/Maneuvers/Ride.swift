import Foundation
import NavPlanning

public enum RideStatus: Sendable, Equatable { case tracking, offRoute, wrongWay, arrived, uncertain }
public enum TurnKind: Sendable, Equatable, CaseIterable {
    case straight, left, right, slightLeft, slightRight, sharpLeft, sharpRight
    case uTurn, roundabout, exitLeft, exitRight, arrive, unknown
}
public enum CardTheme: Sendable, Equatable { case dark, daylight }
public enum RideUnits: Sendable, Equatable { case metric, imperial }

public struct RideFix: Sendable, Equatable {
    public let coordinate: RouteCoordinate
    public let timestamp: Date
    public let accuracy: Double
    public let speed: Double?

    public init(coordinate: RouteCoordinate, timestamp: Date, accuracy: Double, speed: Double?) {
        self.coordinate = coordinate
        self.timestamp = timestamp
        self.accuracy = accuracy
        self.speed = speed
    }
}

public struct RideProgress: Sendable, Equatable {
    public let status: RideStatus
    public let stepIndex: Int
    public let distanceToTurn: Double
    public let remaining: Double
    public let secondsRemaining: Double
    public let speed: Double?

    public init(status: RideStatus, stepIndex: Int, distanceToTurn: Double,
                remaining: Double, secondsRemaining: Double, speed: Double?) {
        self.status = status
        self.stepIndex = stepIndex
        self.distanceToTurn = distanceToTurn
        self.remaining = remaining
        self.secondsRemaining = secondsRemaining
        self.speed = speed
    }
}

public struct Maneuver: Sendable, Equatable {
    public let kind: TurnKind
    public let road: String?
    public let instruction: String

    public init(kind: TurnKind, road: String?, instruction: String) {
        self.kind = kind
        self.road = road
        self.instruction = instruction
    }
}

public struct DashboardCard: Sendable, Equatable {
    public let maneuver: Maneuver
    public let progress: RideProgress
    public let arrival: Date

    public init(maneuver: Maneuver, progress: RideProgress, arrival: Date) {
        self.maneuver = maneuver
        self.progress = progress
        self.arrival = arrival
    }
}

public func dashboardCard(route: RouteModel, progress: RideProgress, now: Date) -> DashboardCard {
    let maneuver: Maneuver
    switch progress.status {
    case .arrived:
        maneuver = Maneuver(kind: .arrive, road: nil, instruction: "Arrived")
    case .tracking where progress.stepIndex == route.steps.count:
        maneuver = Maneuver(kind: .arrive, road: nil, instruction: "Destination ahead")
    case .tracking where route.steps.indices.contains(progress.stepIndex):
        maneuver = ManeuverClassifier.classify(route.steps[progress.stepIndex])
    default:
        maneuver = Maneuver(kind: .unknown, road: nil, instruction: "Guidance unavailable")
    }
    return DashboardCard(maneuver: maneuver, progress: progress,
                         arrival: now.addingTimeInterval(progress.secondsRemaining))
}

/// Poll on the render clock even when GPS stops delivering fixes.
public struct RideSession: Sendable {
    private static let maximumFixAge: TimeInterval = 5
    private static let locationWarningAge: TimeInterval = 10
    private let route: RouteModel
    private var tracker: RideTracker
    private var last: (Date, RideProgress)?

    public init(route: RouteModel) throws {
        self.route = route
        tracker = try RideTracker(route: route)
    }

    public mutating func receive(_ fix: RideFix, now: Date) {
        let age = now.timeIntervalSince(fix.timestamp)
        guard (0...Self.maximumFixAge).contains(age),
              last.map({ fix.timestamp > $0.0 }) ?? true else { return }
        last = (fix.timestamp, tracker.update(fix))
    }

    public func followingManeuver(after index: Int) -> (maneuver: Maneuver, gap: Double)? {
        tracker.following(after: index)
    }

    public func card(at now: Date) -> DashboardCard {
        if let (timestamp, progress) = last, (0...Self.locationWarningAge).contains(now.timeIntervalSince(timestamp)) {
            return dashboardCard(route: route, progress: progress, now: timestamp)
        }
        let unavailable = RideProgress(status: .uncertain, stepIndex: 0, distanceToTurn: 0,
                                       remaining: 0, secondsRemaining: 0, speed: nil)
        return dashboardCard(route: route, progress: unavailable, now: now)
    }
}
