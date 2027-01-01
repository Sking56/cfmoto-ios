import Dispatch
import EasyConnectTransport
import Foundation

var arguments = Array(CommandLine.arguments.dropFirst())
let dashboard = arguments.first == "--dashboard"
if dashboard { arguments.removeFirst() }
var stopAfter: Double?
if arguments.first == "--stop-after", arguments.count >= 2 {
    stopAfter = Double(arguments[1]); arguments.removeFirst(2)
    guard let stopAfter, stopAfter.isFinite, (0.05...5).contains(stopAfter) else { exit(2) }
}
guard arguments.count == 4, let configuration = try? EasyConnectTestConfiguration(
    host: "127.0.0.1", ports: arguments.compactMap(UInt16.init), scope: .loopback,
    profile: dashboard ? .dashboard : .simulator) else {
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
let session = EasyConnectTestSession(configuration: configuration, updated: { result.update($0) })
session.start()
if let stopAfter { DispatchQueue.global().asyncAfter(deadline: .now() + stopAfter) { session.stop() } }
if result.done.wait(timeout: .now() + 35) == .timedOut {
    session.stop()
    guard result.done.wait(timeout: .now() + 5) == .success else { exit(1) }
}
let snapshot = result.result()
let summary: [String: Any] = ["result": snapshot.phase == .completed ? "PASS" : "STOPPED",
                              "mode": dashboard ? "dashboard-loopback" : "synthetic-no-crypto", "frames": snapshot.frames,
                              "keyframes": snapshot.keyframes, "reason": snapshot.failure?.rawValue ?? "completed"]
print(String(decoding: try JSONSerialization.data(withJSONObject: summary, options: [.sortedKeys]), as: UTF8.self))
exit(snapshot.phase == .completed ? 0 : 1)
