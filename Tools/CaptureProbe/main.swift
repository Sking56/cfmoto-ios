import CaptureReceiver
import CapturedVideo
import CoreMedia
import CoreVideo
import Foundation
import OpenCFMotoVideo

// Synthetic host driver uses the same bounded capture session, never a screen API.
func nv12(_ sequence: UInt64) throws -> CVPixelBuffer {
    var buffer: CVPixelBuffer?
    guard CVPixelBufferCreate(kCFAllocatorDefault, 800, 384, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                              [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer) == kCVReturnSuccess,
          let buffer else { throw VideoError.invalidFrame }
    guard CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { throw VideoError.invalidFrame }
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    for plane in 0..<2 {
        guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, plane) else { throw VideoError.invalidFrame }
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
        for y in 0..<CVPixelBufferGetHeightOfPlane(buffer, plane) {
            memset(base.advanced(by: y * stride), plane == 0 ? Int32(30 + sequence % 10 * 20) : 128, stride)
        }
    }
    return buffer
}

do {
    guard let code = try FileHandle.standardInput.read(upToCount: 257), code.count <= 256 else { throw ReceiverError.invalidCode }
    let configuration = try ReceiverConfiguration(code: String(decoding: code, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines), loopbackTest: true)
    let finished = DispatchSemaphore(value: 0), settled = DispatchSemaphore(value: 0)
    let session = try CapturedVideoSession(generation: 1, configuration: configuration,
                                          ended: { _ in finished.signal() }, settled: { settled.signal() })
    guard session.begin() else { throw ReceiverError.finished }
    let source = try SyntheticFrameSource(width: 800, height: 384)
    let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "org.opencfmoto.synthetic-capture"))
    var sequence: UInt64 = 0
    let useNV12 = CommandLine.arguments.contains("--nv12")
    timer.schedule(deadline: .now(), repeating: 1.0 / 30)
    timer.setEventHandler {
        do {
            let buffer = try useNV12 ? nv12(sequence) : source.frame(sequence: sequence)
            session.offer(buffer, presentationTime: CMTime(value: Int64(sequence), timescale: 30))
            sequence += 1
        } catch { session.stop(); finished.signal() }
    }
    timer.resume()
    let completed = finished.wait(timeout: .now() + 20) == .success
    timer.cancel(); session.stop()
    guard settled.wait(timeout: .now() + 10) == .success, completed else { throw ReceiverError.deadline }
    let snapshot = session.snapshot()
    print("{\"encoded\":\(snapshot.encoded),\"sent\":\(snapshot.sent),\"queued\":\(snapshot.queued)}")
} catch { print("CAPTURE PROBE STOPPED"); exit(1) }
