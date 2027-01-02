import CoreGraphics

public enum RoadKind: String, Sendable { case major, local, minor }

public struct ProjectedRoad: Sendable {
    public let points: [CGPoint]
    public let name: String?
    public let kind: RoadKind

    public init(points: [CGPoint], name: String?, kind: RoadKind) {
        self.points = points
        self.name = name
        self.kind = kind
    }
}
