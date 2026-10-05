import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox
#if SWIFT_PACKAGE
import OpenCFMotoVideo
import CaptureReceiver
#endif

public struct CaptureVideoSnapshot: Equatable, Sendable {
    public var encoded: UInt64 = 0
    public var dropped: UInt64 = 0
    public var sent: UInt64 = 0
    public var encoderResets: UInt64 = 0
    public var encoderResetOperation: VideoOperation?
    public var queued: Int = 0
    public var status = "Idle"
    public init() {}
}

private struct OwnedCaptureFrame: @unchecked Sendable {
    let buffer: CVPixelBuffer
    let time: CMTime
}

// Worker-owned interface permits deterministic replacement/Stop tests without a screen source.
protocol CapturedVideoEncoding: AnyObject {
    func encode(_ buffer: CVPixelBuffer, sequence: UInt64, generation: UInt64, forceKeyframe: Bool,
                presentationTime: CMTime?) throws -> EncodedAccessUnit
    func close()
}

extension H264Encoder: CapturedVideoEncoding {}

// One pixel buffer can be queued/in-flight; one lock owns admission and encoded output.
public final class CapturedVideoSession: @unchecked Sendable {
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

    public func offer(_ buffer: CVPixelBuffer, presentationTime: CMTime) {
        lock.lock()
        guard active, !closed else { lock.unlock(); return }
        let time = presentationTime.seconds
        guard presentationTime.isNumeric, time.isFinite,
              lastTime.map({ CMTimeCompare(presentationTime, $0) > 0 &&
                  CMTimeCompare(CMTimeSubtract(presentationTime, $0), CMTime(value: 1, timescale: 30)) >= 0 }) ?? true, !busy else {
            snapshotValue.dropped &+= 1; lock.unlock(); return
        }
        busy = true; lastTime = presentationTime
        let frame = OwnedCaptureFrame(buffer: buffer, time: presentationTime)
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
        var submitted = false
        do {
            let format = CVPixelBufferGetPixelFormatType(frame.buffer)
            guard CVPixelBufferGetWidth(frame.buffer) == 800, CVPixelBufferGetHeight(frame.buffer) == 384,
                  sourceFormat.map({ $0 == format }) ?? true else { throw VideoError.invalidFrame }
            if encoder == nil {
                encoder = try makeEncoder(format)
                sourceFormat = format
            }
            guard let encoder else { throw VideoError.missingOutput }
            lock.lock()
            let live = active && !closed
            lock.unlock()
            guard live else { encoder.close(); self.encoder = nil; return }
            submitted = true
            let unit = try encoder.encode(frame.buffer, sequence: sequence, generation: generation,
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

    static func encoderIssue(_ error: Error) -> String {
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
            self.settled()
        }
    }
}
