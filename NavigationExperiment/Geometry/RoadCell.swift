import Foundation

public struct RoadCell: Hashable, Sendable {
    public let x: Int
    public let y: Int
    public init(x: Int, y: Int) { self.x = x; self.y = y }
    public var id: String { "tiger-v1-\(x)-\(y)" }
    public var west: Double { Double(x) / 50 }
    public var south: Double { Double(y) / 50 }
    public var east: Double { (Double(x) + 1) / 50 }
    public var north: Double { (Double(y) + 1) / 50 }
}

public protocol RoadProviding: Sendable {
    func fetch(_ cell: RoadCell) async throws -> Data
}
