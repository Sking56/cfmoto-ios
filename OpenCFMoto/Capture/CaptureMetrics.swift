import Foundation

public struct CaptureFrameMetadata: Sendable {
    public let complete: Bool
    public let valid: Bool
    public let width: Int
    public let height: Int
    public let pixelFormat: UInt32
    public let planes: Int
    public let presentationTime: Double
    public let orientation: Int?

    public init(complete: Bool, valid: Bool, width: Int = 0, height: Int = 0,
                pixelFormat: UInt32 = 0, planes: Int = 0, presentationTime: Double = .nan, orientation: Int? = nil) {
        self.complete = complete; self.valid = valid
        self.width = width; self.height = height; self.pixelFormat = pixelFormat
        self.planes = planes; self.presentationTime = presentationTime; self.orientation = orientation
    }
}

public struct CaptureSnapshot: Sendable, Equatable {
    public var frames: UInt64 = 0
    public var incomplete: UInt64 = 0
    public var invalid: UInt64 = 0
    public var width: Int = 0
    public var height: Int = 0
    public var pixelFormat: UInt32 = 0
    public var planes: Int = 0
    public var presentationTime: Double?
    public var orientation: Int?
    public init() {}
}

// One lock protects all metadata; no sample buffer or pixels cross this boundary.
public final class CaptureMetrics: @unchecked Sendable {
    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var closedThrough: UInt64?
    private var active = false
    private var value = CaptureSnapshot()
    public init() {}

    @discardableResult
    public func begin(_ generation: UInt64) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard generation > self.generation, closedThrough.map({ generation > $0 }) ?? true else { return false }
        self.generation = generation; active = true; value = CaptureSnapshot()
        return true
    }

    public func end(generation: UInt64? = nil) {
        lock.lock(); defer { lock.unlock() }
        let terminal = generation ?? self.generation
        closedThrough = max(closedThrough ?? 0, terminal)
        if terminal != self.generation { return }
        active = false
    }

    public func reset() {
        lock.lock(); defer { lock.unlock() }
        closedThrough = max(closedThrough ?? 0, generation)
        active = false; value = CaptureSnapshot()
    }

    public func observe(_ frame: CaptureFrameMetadata, generation: UInt64) {
        lock.lock(); defer { lock.unlock() }
        guard active, generation == self.generation else { return }
        guard frame.valid else { value.invalid &+= 1; return }
        guard frame.complete else { value.incomplete &+= 1; return }
        guard frame.width > 0, frame.height > 0, frame.width <= 8192, frame.height <= 8192,
              frame.presentationTime.isFinite,
              value.presentationTime.map({ frame.presentationTime > $0 }) ?? true else {
            value.invalid &+= 1; return
        }
        value.frames &+= 1
        value.width = frame.width; value.height = frame.height; value.pixelFormat = frame.pixelFormat
        value.planes = frame.planes; value.presentationTime = frame.presentationTime; value.orientation = frame.orientation
    }

    public func snapshot() -> CaptureSnapshot {
        lock.lock(); defer { lock.unlock() }
        return value
    }
}
