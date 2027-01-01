import Dispatch
import CoreMedia
import CapturedVideo
import OpenCFMotoVideo
import EasyConnectTransport
import Foundation

var arguments = Array(CommandLine.arguments.dropFirst())
let dashboard = arguments.first == "--dashboard"
if dashboard { arguments.removeFirst() }
let fixture = dashboard && arguments.first == "--display-fixture"
if fixture { arguments.removeFirst() }
let display = fixture ? DashboardFrames() : nil
var duration: MirrorDuration?
if fixture && arguments.first == "--minutes", arguments.count >= 2 {
    guard let minutes = Int(arguments[1]), let choice = MirrorDuration(rawValue: minutes), choice != .manual else { exit(2) }
    duration = choice
    arguments.removeFirst(2)
}
func offerFixture(_ sequence: Int) {
    guard let display else { return }
    do {
        let source = try SyntheticFrameSource(width: 800, height: 400)
        display.offer(try source.frame(sequence: UInt64(sequence)), time: CMTime(value: Int64(sequence), timescale: 30),
                      layout: CaptureImageLayout(orientation: 1))
    } catch { display.stop() }
}
var stopAfter: Double?
if arguments.first == "--stop-after", arguments.count >= 2 {
    stopAfter = Double(arguments[1]); arguments.removeFirst(2)
    guard let stopAfter, stopAfter.isFinite, (0.05...5).contains(stopAfter) else { exit(2) }
}
guard arguments.count == 4, let configuration = try? EasyConnectTestConfiguration(
    host: "127.0.0.1", ports: arguments.compactMap(UInt16.init), scope: .loopback,
    profile: dashboard ? .dashboard : .simulator, fixtureDisplay: display, fixtureDuration: duration) else {
    print("Usage: EasyConnectProbe [--dashboard] [--stop-after seconds] wake-port pxc-port media-control-port media-data-port")
    exit(2)
}

final class ResultBox: @unchecked Sendable {
    let done = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var snapshot = EasyConnectTestSnapshot()
    func update(_ snapshot: EasyConnectTestSnapshot) {
        guard !snapshot.active else { return }
        lock.lock(); self.snapshot = snapshot; lock.unlock(); done.signal()
    }
    func result() -> EasyConnectTestSnapshot { lock.lock(); defer { lock.unlock() }; return snapshot }
}

let result = ResultBox()
offerFixture(0)
let session = EasyConnectTestSession(configuration: configuration, updated: { snapshot in
    if snapshot.phase == .streaming { offerFixture(snapshot.frames) }
    result.update(snapshot)
})
session.start()
if let stopAfter { DispatchQueue.global().asyncAfter(deadline: .now() + stopAfter) { session.stop() } }
if result.done.wait(timeout: .now() + .seconds(35 + (duration?.rawValue ?? 0) * 60)) == .timedOut {
    session.stop()
    guard result.done.wait(timeout: .now() + 5) == .success else { exit(1) }
}
let snapshot = result.result()
var summary: [String: Any] = ["result": snapshot.phase == .completed ? "PASS" : "STOPPED",
                              "mode": dashboard ? "dashboard-loopback" : "synthetic-no-crypto", "frames": snapshot.frames,
                              "keyframes": snapshot.keyframes, "reason": snapshot.failure?.rawValue ?? "completed"]
summary["elapsed_ms"] = snapshot.elapsedMS
summary["media_starts"] = snapshot.mediaStarts
summary["sent_frames"] = snapshot.sentFrames
summary["sent_video_bytes"] = snapshot.sentVideoBytes
summary["wake_ms"] = snapshot.wakeAcceptedMS
summary["first_frame_ms"] = snapshot.firstFrameMS
summary["last_frame_ms"] = snapshot.lastFrameMS
if snapshot.failure == .deadline { summary["timeout_stage"] = snapshot.waitingFor }
print(String(decoding: try JSONSerialization.data(withJSONObject: summary, options: [.sortedKeys]), as: UTF8.self))
exit(snapshot.phase == .completed ? 0 : 1)
