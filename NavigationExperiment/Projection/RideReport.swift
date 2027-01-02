import Foundation

public enum ReportThermalState: String, Encodable, Sendable {
    case nominal, fair, serious, critical, unknown
}

/// A shareable snapshot of aggregate measurements. No route, timestamps,
/// identifiers, free-form messages or device information are included.
public struct RideReport: Encodable, Equatable, Sendable {
    public struct ProjectionSummary: Encodable, Equatable, Sendable {
        public let backgroundSent: Int
        public let backgroundRendered: Int
        public let backgroundFixes: Int
        public let protectedSent: Int
        public let protectedRendered: Int
        public let protectedFixes: Int
        public let longestSampledSendGap: TimeInterval

        fileprivate init(_ evidence: ProjectionEvidence) {
            backgroundSent = RideReport.count(evidence.backgroundSent)
            backgroundRendered = RideReport.count(evidence.backgroundRendered)
            backgroundFixes = RideReport.count(evidence.backgroundFixes)
            protectedSent = RideReport.count(evidence.protectedSent)
            protectedRendered = RideReport.count(evidence.protectedRendered)
            protectedFixes = RideReport.count(evidence.protectedFixes)
            longestSampledSendGap = RideReport.duration(evidence.longestSendGap)
        }
    }

    public let schemaVersion: Int
    public let elapsed: TimeInterval
    public let rendered: Int
    public let sent: Int
    public let fixes: Int
    public let renderedFPS: Double
    public let sentFPS: Double
    public let longestFixGap: TimeInterval
    public let longestWriteGap: TimeInterval?
    public let batteryChangePercentagePoints: Double?
    public let peakThermalState: ReportThermalState
    public let retries: Int
    public let projection: ProjectionSummary?

    public init(elapsed: TimeInterval, rendered: Int, sent: Int, fixes: Int,
                longestFixGap: TimeInterval, longestWriteGap: TimeInterval? = nil,
                batteryChange: Float?, thermal: ReportThermalState, retries: Int,
                evidence: ProjectionEvidence? = nil) {
        schemaVersion = 1
        self.elapsed = Self.duration(elapsed)
        self.rendered = Self.count(rendered)
        self.sent = Self.count(sent)
        self.fixes = Self.count(fixes)
        renderedFPS = Self.rate(self.rendered, seconds: self.elapsed)
        sentFPS = Self.rate(self.sent, seconds: self.elapsed)
        self.longestFixGap = Self.duration(longestFixGap)
        self.longestWriteGap = longestWriteGap.flatMap { $0.isFinite && $0 >= 0 ? Self.duration($0) : nil }
        batteryChangePercentagePoints = batteryChange.flatMap {
            $0.isFinite ? min(100, max(-100, Double($0) * 100)) : nil
        }
        peakThermalState = thermal
        self.retries = Self.count(retries)
        projection = evidence.map(ProjectionSummary.init)
    }

    /// Encodes in memory. Sharing is left to the user.
    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    private static func count(_ value: Int) -> Int { min(100_000_000, max(0, value)) }

    private static func duration(_ value: TimeInterval) -> TimeInterval {
        value.isFinite ? min(604_800, max(0, value)) : 0
    }

    private static func rate(_ count: Int, seconds: TimeInterval) -> Double {
        guard seconds > 0 else { return 0 }
        return min(240, Double(count) / seconds)
    }
}
