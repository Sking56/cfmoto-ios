import Foundation
import NavPlanning

extension VectorTile {
    private static let side = 1 << 14

    /// XYZ zoom 14. The eastern seam wraps to the same column as -180°.
    public init?(coordinate: RouteCoordinate) {
        guard abs(coordinate.latitude) <= 85.0511287798066 else { return nil }
        let scale = Double(Self.side)
        let x = Int(floor((coordinate.longitude + 180) / 360 * scale))
        let y = Int(floor((1 - asinh(tan(coordinate.latitude * .pi / 180)) / .pi) * scale / 2))
        self.init(x: x % Self.side, y: min(Self.side - 1, max(0, y)))
    }

    /// Center and edge-sharing tiles take priority over diagonals.
    public var neighbors: [VectorTile] {
        guard (0..<Self.side).contains(x), (0..<Self.side).contains(y) else { return [] }
        return [(0,0), (0,-1), (1,0), (0,1), (-1,0),
                (-1,-1), (1,-1), (1,1), (-1,1)].compactMap { dx, dy in
            guard (0..<Self.side).contains(y + dy) else { return nil }
            return VectorTile(x: (x + dx + Self.side) % Self.side, y: y + dy)
        }
    }
}
