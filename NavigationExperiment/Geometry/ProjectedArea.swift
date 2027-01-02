import CoreGraphics

public enum AreaKind: String, Sendable {
    case building, water, park
}

/// Polygon rings in the same top-left 800 × 400 space as ProjectedRoad.
/// The first ring is the exterior. Subsequent rings are holes.
public struct ProjectedArea: Sendable {
    public let rings: [[CGPoint]]
    public let kind: AreaKind

    public init(rings: [[CGPoint]], kind: AreaKind) {
        self.rings = rings
        self.kind = kind
    }
}
