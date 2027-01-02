import CoreMedia
import CoreImage
import CoreVideo
import Foundation
import ImageIO
import VideoToolbox
#if SWIFT_PACKAGE
import OpenCFMotoVideo
import CaptureReceiver
#endif

public struct CaptureVideoSnapshot: Equatable, Sendable {
    public static let layoutRevision = "4"
    public var encoded: UInt64 = 0
    public var dropped: UInt64 = 0
    public var sent: UInt64 = 0
    public var encoderResets: UInt64 = 0
    public var encoderResetOperation: VideoOperation?
    public var queued: Int = 0
    public var status = "Idle"
    public var orientationSource = CaptureOrientationSource.missing
    public var orientationsSeen: UInt8 = 0
    public var missingOrientation: UInt64 = 0
    public var normalized: UInt64 = 0
    public var contentWidth: Int = 0
    public var contentHeight: Int = 0
    public var uprightWidth: Int = 0
    public var uprightHeight: Int = 0
    public var fitScale: Double = 0
    public var orientationSummary: String {
        let values = (1...8).filter { orientationsSeen & (1 << ($0 - 1)) != 0 }.map(String.init)
        return values.isEmpty ? "None" : values.joined(separator: ", ")
    }
    public init() {}
}

public enum CaptureOrientationSource: String, Sendable {
    case missing = "Missing"
    case sample = "Sample"
    case buffer = "Buffer"
    case both = "Sample + buffer"
    case explicit = "Explicit"
    case conflicting = "Conflicting"
}

public struct CaptureLayoutKeys {
    public init(orientation: String, contentRect: String, scaleFactor: String) {
        self.orientation = orientation
        self.contentRect = contentRect
        self.scaleFactor = scaleFactor
    }

    let orientation: String
    let contentRect: String
    let scaleFactor: String
}

private struct OwnedCaptureFrame: @unchecked Sendable {
    let buffer: CVPixelBuffer
    let time: CMTime
    let layout: CaptureImageLayout
}

public struct CaptureImageLayout: Sendable {
    public let orientation: Int?
    let contentRect: CGRect?
    let scaleFactor: Double
    private var validMetadata = true
    private(set) var orientationSource: CaptureOrientationSource

    public init(orientation: Int? = nil, contentRect: CGRect? = nil, scaleFactor: Double = 1) {
        self.orientation = orientation; self.contentRect = contentRect; self.scaleFactor = scaleFactor
        orientationSource = orientation == nil ? .missing : .explicit
    }

    static func rectangle(_ value: Any?) -> CGRect? {
        if let rect = value as? CGRect { return rect }
        if let dictionary = value as? [String: Any] { return CGRect(dictionaryRepresentation: dictionary as CFDictionary) }
        return nil
    }

    static func attachments(orientation: Any?, contentRect: Any?, scaleFactor: Any?) -> CaptureImageLayout {
        func number(_ value: Any?) -> Double? {
            guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() else { return nil }
            return value.doubleValue
        }
        let rawOrientation = number(orientation), rect = rectangle(contentRect), scale = number(scaleFactor)
        let integer = rawOrientation.flatMap { Int(exactly: $0) }
        var result = CaptureImageLayout(orientation: integer, contentRect: rect, scaleFactor: scale ?? 1)
        result.validMetadata = (orientation == nil || integer != nil) &&
            (contentRect == nil || rect != nil) && (scaleFactor == nil || scale != nil)
        return result
    }

    public static func sampleBuffer(_ buffer: CMSampleBuffer, keys: CaptureLayoutKeys) -> CaptureImageLayout {
        let sample = (CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[String: Any]])?.first ?? [:]
        let sampleOrientation = sample[keys.orientation], sampleRect = sample[keys.contentRect], sampleScale = sample[keys.scaleFactor]
        let bufferOrientation = CMGetAttachment(buffer, key: keys.orientation as CFString, attachmentModeOut: nil)
        let bufferRect = CMGetAttachment(buffer, key: keys.contentRect as CFString, attachmentModeOut: nil)
        let bufferScale = CMGetAttachment(buffer, key: keys.scaleFactor as CFString, attachmentModeOut: nil)
        let sampleLayout = attachments(orientation: sampleOrientation, contentRect: sampleRect, scaleFactor: sampleScale)
        let bufferLayout = attachments(orientation: bufferOrientation, contentRect: bufferRect, scaleFactor: bufferScale)
        var result = attachments(orientation: sampleOrientation ?? bufferOrientation,
                                 contentRect: sampleRect ?? bufferRect, scaleFactor: sampleScale ?? bufferScale)
        let orientationConflict = sampleOrientation != nil && bufferOrientation != nil && sampleLayout.orientation != bufferLayout.orientation
        let rectConflict = sampleRect != nil && bufferRect != nil && sampleLayout.contentRect != bufferLayout.contentRect
        let scaleConflict = sampleScale != nil && bufferScale != nil && sampleLayout.scaleFactor != bufferLayout.scaleFactor
        result.validMetadata = result.validMetadata && sampleLayout.validMetadata && bufferLayout.validMetadata &&
            !orientationConflict && !rectConflict && !scaleConflict
        switch (sampleOrientation != nil, bufferOrientation != nil) {
        case (false, false): result.orientationSource = .missing
        case (true, false): result.orientationSource = .sample
        case (false, true): result.orientationSource = .buffer
        case (true, true): result.orientationSource = orientationConflict ? .conflicting : .both
        }
        return result
    }

    func pixels(in bounds: CGRect = CGRect(x: 0, y: 0, width: 800, height: 384)) throws -> CGRect {
        guard validMetadata, scaleFactor.isFinite, (1...4).contains(scaleFactor) else { throw VideoError.invalidFrame }
        guard let contentRect else { return bounds }
        guard [contentRect.origin.x, contentRect.origin.y, contentRect.width, contentRect.height].allSatisfy({ $0.isFinite }),
              contentRect.width > 0, contentRect.height > 0 else { throw VideoError.invalidFrame }
        let rect = CGRect(x: contentRect.minX * scaleFactor, y: contentRect.minY * scaleFactor,
                          width: contentRect.width * scaleFactor, height: contentRect.height * scaleFactor)
        guard rect.width >= 1, rect.height >= 1, bounds.contains(rect) else { throw VideoError.invalidFrame }
        return rect
    }
}

// Serial-worker-owned: at most two rendered surfaces, with no pixel inspection or persistence.
final class CaptureImageNormalizer {
    private let width: Int
    private let height: Int

    init(width: Int = 800, height: Int = 384) {
        self.width = width
        self.height = height
    }

    private let context = CIContext(options: [.cacheIntermediates: false])
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private var pool: CVPixelBufferPool?
    private var format: OSType?

    func normalize(_ buffer: CVPixelBuffer, layout: CaptureImageLayout) throws -> CVPixelBuffer {
        let sourceBounds = try CapturedVideoSession.sourceBounds(buffer)
        let rawOrientation = layout.orientation ?? 1
        guard let value = UInt32(exactly: rawOrientation), let orientation = CGImagePropertyOrientation(rawValue: value) else {
            throw VideoError.invalidFrame
        }
        // Undo the captured surface's quarter-turn; keep the raw orientation in diagnostics.
        let correction: CGImagePropertyOrientation
        switch orientation {
        case .right: correction = .left
        case .left: correction = .right
        default: correction = orientation
        }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let rect = try layout.pixels(in: sourceBounds)
        if orientation == .up, rect == bounds, sourceBounds == bounds { return buffer }
        let pixelFormat = CVPixelBufferGetPixelFormatType(buffer)
        guard [kCVPixelFormatType_32BGRA, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange].contains(pixelFormat),
              format.map({ $0 == pixelFormat }) ?? true else { throw VideoError.invalidFrame }
        if pool == nil {
            let attributes = [kCVPixelBufferWidthKey: width, kCVPixelBufferHeightKey: height,
                              kCVPixelBufferPixelFormatTypeKey: pixelFormat,
                              kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
            guard CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes, &pool) == kCVReturnSuccess else {
                throw VideoError.invalidFrame
            }
            format = pixelFormat
        }
        guard let pool else { throw VideoError.invalidFrame }
        var rendered: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(kCFAllocatorDefault, pool,
            [kCVPixelBufferPoolAllocationThresholdKey: 2] as CFDictionary, &rendered)
        guard status == kCVReturnSuccess, let rendered else { throw VideoError.invalidFrame }
        CVBufferSetAttachments(rendered, [kCVImageBufferColorPrimariesKey: kCVImageBufferColorPrimaries_ITU_R_709_2,
            kCVImageBufferTransferFunctionKey: kCVImageBufferTransferFunction_sRGB,
            kCVImageBufferYCbCrMatrixKey: kCVImageBufferYCbCrMatrix_ITU_R_709_2] as CFDictionary, .shouldPropagate)
        // ScreenCaptureKit's content rect is in surface points; Core Image uses a bottom-left pixel origin.
        let crop = CGRect(x: rect.minX, y: sourceBounds.height - rect.maxY, width: rect.width, height: rect.height)
        let image = CIImage(cvPixelBuffer: buffer).cropped(to: crop).oriented(correction)
        let extent = image.extent
        let scale = min(bounds.width / extent.width, bounds.height / extent.height)
        let fitted = image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .transformed(by: CGAffineTransform(translationX: (bounds.width - extent.width * scale) / 2,
                                              y: (bounds.height - extent.height * scale) / 2))
        let output = fitted.composited(over: CIImage(color: .black).cropped(to: bounds)).cropped(to: bounds)
        let destination = CIRenderDestination(pixelBuffer: rendered)
        destination.colorSpace = colorSpace
        destination.isFlipped = true
        do {
            let task = try context.startTask(toRender: output, from: bounds, to: destination, at: .zero)
            _ = try task.waitUntilCompleted()
        } catch { throw VideoError.invalidFrame }
        return rendered
    }

    func close() {
        context.clearCaches()
        if let pool { CVPixelBufferPoolFlush(pool, .excessBuffers) }
        pool = nil; format = nil
    }
}

// One capture generation, one latest complete surface. The EasyConnect worker
// owns the encoder and consumes this mailbox only for explicit dashboard pulls.
public final class DashboardFrames: @unchecked Sendable {
    private let lock = NSLock()
    private var latest: OwnedCaptureFrame?
    private var captured = 0
    private var replaced = 0
    private var unread = false
    private var firstOffer: TimeInterval?
    public var statistics: (captured: Int, replaced: Int, seconds: Double) {
        lock.lock(); defer { lock.unlock() }
        return (captured, replaced, firstOffer.map { ProcessInfo.processInfo.systemUptime - $0 } ?? 0)
    }
    private var closed = false
    private var cancellation: (@Sendable () -> Void)?

    public init() {}

    public func offer(_ buffer: CVPixelBuffer, time: CMTime, layout: CaptureImageLayout) {
        guard time.isNumeric, time.seconds.isFinite else { return }
        lock.lock(); defer { lock.unlock() }
        guard !closed, latest.map({ CMTimeCompare(time, $0.time) > 0 }) ?? true else { return }
        if firstOffer == nil { firstOffer = ProcessInfo.processInfo.systemUptime }
        captured += 1
        if unread { replaced += 1 }
        unread = true
        latest = OwnedCaptureFrame(buffer: buffer, time: time, layout: layout)
    }

    public func onStop(_ cancel: @escaping @Sendable () -> Void) {
        lock.lock()
        if closed { lock.unlock(); cancel(); return }
        cancellation = cancel
        lock.unlock()
    }

    public func stop() {
        lock.lock()
        closed = true
        latest = nil
        let cancel = cancellation
        cancellation = nil
        lock.unlock()
        cancel?()
    }

    public var hasFrame: Bool {
        lock.lock(); defer { lock.unlock() }
        return !closed && latest != nil
    }

    public var active: Bool {
        lock.lock(); defer { lock.unlock() }
        return !closed
    }

    fileprivate func read() -> OwnedCaptureFrame? {
        lock.lock(); defer { lock.unlock() }
        unread = false
        return latest
    }
}

// Retain the most recent normalized image for pulls while the display is static.
// Serial use only. Never return media after the sharing generation is closed.
public final class DashboardVideoEncoder {
    private let frames: DashboardFrames
    private let normalizer: CaptureImageNormalizer
    private let width: Int
    private let height: Int
    private let fps: Int32
    private var lastTime: CMTime?
    private var image: CVPixelBuffer?
    private var encoder: (any CapturedVideoEncoding)?
    private let makeEncoder: (OSType) throws -> any CapturedVideoEncoding
    private let uptime: () -> TimeInterval
    private var resetTimes: [TimeInterval] = []
    private var resets = 0
    private var lastGeneration: UInt64?
    private var needsKeyframe = true
    private var closed = false
    public var resetCount: Int { resets }

    public convenience init(frames: DashboardFrames, width: Int, height: Int, fps: Int32) throws {
        try self.init(frames: frames, width: width, height: height, fps: fps,
                      uptime: { ProcessInfo.processInfo.systemUptime },
                      makeEncoder: { format in
                          try H264Encoder(width: width, height: height, framesPerSecond: fps, pixelFormat: format)
                      })
    }

    // Serial caller owns the encoder and clock. Frame mailbox Stop may occur concurrently.
    init(frames: DashboardFrames, width: Int, height: Int, fps: Int32,
         uptime: @escaping () -> TimeInterval,
         makeEncoder: @escaping (OSType) throws -> any CapturedVideoEncoding) throws {
        guard (320...1280).contains(width), (160...720).contains(height),
              width % 16 == 0, height % 16 == 0, (1...30).contains(fps) else {
            throw VideoError.invalidConfiguration
        }
        self.frames = frames; self.width = width; self.height = height; self.fps = fps
        self.uptime = uptime; self.makeEncoder = makeEncoder
        normalizer = CaptureImageNormalizer(width: width, height: height)
    }

    private static func recoverable(_ error: Error) -> Bool {
        // Real-time VideoToolbox can drop a frame under scene-change load.
        if let error = error as? VideoError, error == .frameDropped { return true }
        guard case .frameworkOperationFailure(let operation, let status) = error as? VideoError,
              [.create, .prepare, .submit, .callback, .completeFrames].contains(operation) else { return false }
        return status == kVTInvalidSessionErr || status == kVTVideoEncoderNotAvailableNowErr ||
            status == kVTVideoEncoderMalfunctionErr
    }

    private func admitReset() -> Bool {
        let now = uptime()
        guard now.isFinite, resetTimes.last.map({ now >= $0 }) ?? true else { return false }
        resetTimes.removeAll { now - $0 >= 10 }
        guard resetTimes.count < 3 else { return false }
        resetTimes.append(now)
        resets += 1
        return true
    }

    public func pull(sequence: UInt64, generation: UInt64, keyframe: Bool) throws -> EncodedAccessUnit? {
        guard !closed, let input = frames.read() else { return nil }
        if lastTime != input.time {
            image = nil
            image = try normalizer.normalize(input.buffer, layout: input.layout)
            lastTime = input.time
        }
        guard let image, frames.active else { return nil }
        if lastGeneration != generation { needsKeyframe = true }

        // At most one replacement per pull. Retry the identical sequence and image;
        // a new encoder starts a new prediction chain with an IDR.
        for attempt in 0...1 {
            guard frames.active, !closed else { return nil }
            do {
                if encoder == nil {
                    encoder = try makeEncoder(CVPixelBufferGetPixelFormatType(image))
                }
                guard frames.active, !closed else {
                    encoder?.close(); encoder = nil
                    return nil
                }
                guard let encoder else { throw VideoError.missingOutput }
                let force = keyframe || sequence == 0 || needsKeyframe
                let result = try encoder.encode(image, sequence: sequence, generation: generation, forceKeyframe: force,
                                                presentationTime: nil)
                guard frames.active, !closed else { return nil }
                guard result.sequence == sequence, result.generation == generation,
                      !force || result.isKeyframe else { throw VideoError.invalidNAL }
                needsKeyframe = false
                lastGeneration = generation
                return result
            } catch {
                encoder?.close(); encoder = nil; needsKeyframe = true
                guard frames.active, !closed else { return nil }
                guard attempt == 0, Self.recoverable(error), admitReset() else { throw error }
            }
        }
        return nil
    }

    public func close() {
        closed = true
        image = nil
        encoder?.close(); encoder = nil
        normalizer.close()
    }
}

// Worker-owned interface permits deterministic replacement/Stop tests without a screen source.
protocol CapturedVideoEncoding: AnyObject {
    func encode(_ buffer: CVPixelBuffer, sequence: UInt64, generation: UInt64, forceKeyframe: Bool,
                presentationTime: CMTime?) throws -> EncodedAccessUnit
    func close()
}

extension H264Encoder: CapturedVideoEncoding {}

// One captured input can be queued/in-flight; one lock owns admission and encoded output.
public final class CapturedVideoSession: @unchecked Sendable {
    public static let captureWidth = 800
    public static let captureHeight = 1600

    static func sourceBounds(_ buffer: CVPixelBuffer) throws -> CGRect {
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        // Embedded platforms may cap requested dimensions to native resolution.
        guard (1...3072).contains(width), (1...3072).contains(height), width * height <= 4_000_000 else {
            throw VideoError.invalidFrame
        }
        return CGRect(x: 0, y: 0, width: width, height: height)
    }

    private let lock = NSLock()
    private let worker: DispatchQueue
    private let generation: UInt64
    private var active = false
    private var closed = false
    private var busy = false
    private var lastTime: CMTime?
    private var frames: FrameQueue
    private var snapshotValue = CaptureVideoSnapshot()
    private var encoder: (any CapturedVideoEncoding)?
    private var sourceFormat: OSType?
    private var sourceSize: CGSize?
    private var normalizer: CaptureImageNormalizer?
    private var resetUsed = false
    private var needsRestartKeyframe = false
    private var sequence: UInt64 = 0
    private var receiver: CaptureReceiver?
    private let ended: @Sendable (String) -> Void
    private let settled: @Sendable () -> Void
    private let beforeEnqueue: @Sendable () -> Void
    private let makeEncoder: @Sendable (OSType) throws -> any CapturedVideoEncoding

    public convenience init(generation: UInt64, configuration: ReceiverConfiguration,
                ended: @escaping @Sendable (String) -> Void, settled: @escaping @Sendable () -> Void) throws {
        try self.init(generation: generation, worker: DispatchQueue(label: "org.opencfmoto.capture-encoder"), ended: ended, settled: settled)
        receiver = CaptureReceiver(configuration: configuration, pull: { [weak self] in self?.pull() },
            sent: { [weak self] frame in self?.sent(frame) }, status: { [weak self] status in self?.updateStatus(status) },
            ended: { [weak self] error in
                guard let self else { return }
                self.stop()
                self.ended(error == .finished ? "Receiver test finished" : "Receiver test stopped (\(error))")
            })
    }

    // Internal transport-free initializer lets tests hold the serial worker deterministically.
    init(generation: UInt64, worker: DispatchQueue, ended: @escaping @Sendable (String) -> Void,
         settled: @escaping @Sendable () -> Void, beforeEnqueue: @escaping @Sendable () -> Void = {},
         makeEncoder: @escaping @Sendable (OSType) throws -> any CapturedVideoEncoding = {
             try H264Encoder(width: 800, height: 384, framesPerSecond: 30, pixelFormat: $0)
         }) throws {
        self.generation = generation; self.worker = worker; self.ended = ended; self.settled = settled
        self.beforeEnqueue = beforeEnqueue
        self.makeEncoder = makeEncoder
        frames = try FrameQueue()
    }

    @discardableResult
    public func begin() -> Bool {
        lock.lock()
        guard !active, !closed else { lock.unlock(); return false }
        active = true; frames.start(generation: generation)
        lock.unlock()
        receiver?.start()
        return true
    }

    public func offer(_ buffer: CVPixelBuffer, presentationTime: CMTime, layout: CaptureImageLayout = CaptureImageLayout()) {
        lock.lock()
        guard active, !closed else { lock.unlock(); return }
        let time = presentationTime.seconds
        guard presentationTime.isNumeric, time.isFinite,
              lastTime.map({ CMTimeCompare(presentationTime, $0) > 0 &&
                  CMTimeCompare(CMTimeSubtract(presentationTime, $0), CMTime(value: 1, timescale: 30)) >= 0 }) ?? true, !busy else {
            snapshotValue.dropped &+= 1; lock.unlock(); return
        }
        busy = true; lastTime = presentationTime
        let frame = OwnedCaptureFrame(buffer: buffer, time: presentationTime, layout: layout)
        beforeEnqueue()
        // Enqueue while admission is locked so Stop teardown cannot overtake this owner.
        worker.async { self.encode(frame) }
        lock.unlock()
    }

    private func encode(_ frame: OwnedCaptureFrame) {
        lock.lock()
        guard active, !closed else { busy = false; lock.unlock(); return }
        let keyframe = frames.waitingForKeyframe
        lock.unlock()
        autoreleasepool { encodeAdmitted(frame, keyframe: keyframe) }
    }

    private func encodeAdmitted(_ frame: OwnedCaptureFrame, keyframe: Bool) {
        var submitted = false
        do {
            let format = CVPixelBufferGetPixelFormatType(frame.buffer)
            let sourceBounds = try Self.sourceBounds(frame.buffer)
            guard sourceSize.map({ $0 == sourceBounds.size }) ?? true,
                  sourceFormat.map({ $0 == format }) ?? true else { throw VideoError.invalidFrame }
            if normalizer == nil { normalizer = CaptureImageNormalizer() }
            guard let normalizer else { throw VideoError.invalidFrame }
            lock.lock()
            if active, !closed { snapshotValue.orientationSource = frame.layout.orientationSource }
            lock.unlock()
            let image = try normalizer.normalize(frame.buffer, layout: frame.layout)
            let rect = try frame.layout.pixels(in: sourceBounds)
            let swapped = (frame.layout.orientation ?? 1) >= 5
            let upright = CGSize(width: swapped ? rect.height : rect.width, height: swapped ? rect.width : rect.height)
            lock.lock()
            if active, !closed {
                if let orientation = frame.layout.orientation, (1...8).contains(orientation) {
                    snapshotValue.orientationsSeen |= 1 << (orientation - 1)
                } else { snapshotValue.missingOrientation &+= 1 }
                if image !== frame.buffer { snapshotValue.normalized &+= 1 }
                snapshotValue.contentWidth = Int(rect.width.rounded())
                snapshotValue.contentHeight = Int(rect.height.rounded())
                snapshotValue.uprightWidth = Int(upright.width.rounded())
                snapshotValue.uprightHeight = Int(upright.height.rounded())
                snapshotValue.fitScale = min(800 / upright.width, 384 / upright.height)
            }
            lock.unlock()
            if encoder == nil {
                encoder = try makeEncoder(format)
                sourceFormat = format
                sourceSize = sourceBounds.size
            }
            guard let encoder else { throw VideoError.missingOutput }
            lock.lock()
            let live = active && !closed
            lock.unlock()
            guard live else { encoder.close(); self.encoder = nil; return }
            submitted = true
            let unit = try encoder.encode(image, sequence: sequence, generation: generation,
                                          forceKeyframe: keyframe, presentationTime: frame.time)
            if needsRestartKeyframe, !unit.isKeyframe { throw VideoError.invalidNAL }
            sequence &+= 1
            lock.lock()
            if active, !closed {
                snapshotValue.encoded &+= 1
                if frames.admit(unit) != .accepted { snapshotValue.dropped &+= 1 }
                snapshotValue.queued = frames.count
                needsRestartKeyframe = false
            }
            busy = false
            lock.unlock()
        } catch {
            if submitted, recoverInvalidEncoder(error) { return }
            lock.lock(); busy = false; let wasActive = active && !closed; lock.unlock()
            stop()
            if wasActive { ended(Self.encoderIssue(error)) }
        }
    }

    private func recoverInvalidEncoder(_ error: Error) -> Bool {
        guard case .frameworkOperationFailure(let operation, let code) = error as? VideoError,
              [.submit, .callback, .completeFrames].contains(operation), code == kVTInvalidSessionErr else { return false }
        lock.lock()
        guard active, !closed, !resetUsed else { lock.unlock(); return false }
        resetUsed = true
        frames.invalidateChain(); snapshotValue.queued = 0
        snapshotValue.dropped &+= 1; snapshotValue.encoderResets &+= 1
        snapshotValue.encoderResetOperation = operation
        lock.unlock()
        encoder?.close(); encoder = nil; needsRestartKeyframe = true
        // The failed sample is never resubmitted; only the next admitted fresh sample can create an encoder.
        lock.lock(); busy = false; lock.unlock()
        return true
    }

    public static func encoderIssue(_ error: Error) -> String {
        let detail: String
        switch error as? VideoError {
        case .frameworkFailure(let code): detail = "framework error \(code)"
        case .frameworkOperationFailure(let operation, let code): detail = "\(operation.rawValue) error \(code)"
        case .invalidConfiguration: detail = "invalid configuration"
        case .invalidFrame: detail = "invalid frame"
        case .invalidNAL: detail = "invalid encoded data"
        case .frameTooLarge: detail = "frame size limit"
        case .missingOutput: detail = "missing output"
        case .frameDropped: detail = "frame dropped"
        case nil: detail = "unknown error"
        }
        // Never interpolate an arbitrary error description into capture diagnostics.
        return "Capture encoder stopped (\(detail))"
    }

    func pull() -> Data? {
        lock.lock(); defer { lock.unlock() }
        guard active, !closed else { return nil }
        let unit = frames.pull()
        snapshotValue.queued = frames.count
        return unit?.bytes
    }

    private func sent(_ frame: Bool) {
        lock.lock(); defer { lock.unlock() }
        if active, !closed, frame { snapshotValue.sent &+= 1 }
    }

    private func updateStatus(_ status: String) {
        lock.lock(); defer { lock.unlock() }
        if active, !closed { snapshotValue.status = status }
    }

    public func snapshot() -> CaptureVideoSnapshot {
        lock.lock(); defer { lock.unlock() }; return snapshotValue
    }

    public func stop() {
        lock.lock()
        guard !closed else { lock.unlock(); return }
        closed = true; active = false; frames.stop(); snapshotValue.queued = 0; snapshotValue.status = "Stopped"
        lock.unlock()
        receiver?.stop()
        worker.async {
            self.encoder?.close(); self.encoder = nil
            self.normalizer?.close(); self.normalizer = nil
            self.settled()
        }
    }
}
