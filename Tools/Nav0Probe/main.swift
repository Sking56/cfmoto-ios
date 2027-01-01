import CapturedVideo
import CoreGraphics
import CoreImage
import CoreMedia
import Darwin
import Dispatch
import EasyConnectTransport
import Foundation
import Nav0Kit
import os

private enum Mode: String {
    case live, freeze, disconnect
}

private func sample(_ path: String) throws {
    let buffer = try NavigationCardRenderer().render(counter: 1, progress: 0)
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
        throw CocoaError(.fileWriteUnknown)
    }
    try CIContext().writePNGRepresentation(
        of: CIImage(cvPixelBuffer: buffer), to: URL(fileURLWithPath: path),
        format: .RGBA8, colorSpace: colorSpace
    )
}

private func run(_ mode: Mode, ports: [UInt16], deadline: DispatchTime) throws -> Int32 {
    let start = DispatchTime.now()
    let stopAt = deadline - .seconds(1) // Reserve time for transport teardown.
    let frames = DashboardFrames()
    defer { frames.stop() }
    let configuration = try EasyConnectTestConfiguration(
        host: "127.0.0.1", ports: ports, scope: .loopback, profile: .dashboard,
        fixtureDisplay: frames, fixtureDuration: .manual
    )
    let terminal = OSAllocatedUnfairLock(initialState: EasyConnectTestSnapshot?.none)
    let finished = DispatchSemaphore(value: 0)
    let session = EasyConnectTestSession(configuration: configuration, updated: { snapshot in
        guard !snapshot.active else { return }
        terminal.withLock { $0 = snapshot }
        finished.signal()
    })

    let renderer = NavigationCardRenderer()
    var rendered: UInt32 = 0
    func draw() throws {
        let counter = rendered + 1
        let buffer = try renderer.render(counter: counter, progress: Int(rendered / 10))
        frames.offer(buffer, time: CMTime(value: Int64(rendered), timescale: 10),
                     layout: CaptureImageLayout(orientation: 1))
        rendered = counter
    }

    // Seed the latest-frame slot before the first possible dashboard pull.
    try draw()
    session.start()
    var failure: String?
    var next = start + .milliseconds(100)
    while true {
        // Only the receiver disconnects. A freeze leaves the last card available
        // to the encoder without advancing its timestamp or counter.
        let frozen = mode == .freeze && next >= start + .seconds(2)
        if finished.wait(timeout: frozen ? stopAt : min(next, stopAt)) == .success { break }
        if DispatchTime.now() >= stopAt {
            failure = "timeout"
            break
        }
        do {
            try autoreleasepool { try draw() }
        } catch {
            failure = "renderFailed"
            break
        }
        // Skip missed ticks instead of drawing a burst after a slow render.
        repeat { next = next + .milliseconds(100) } while next <= DispatchTime.now()
    }
    if failure != nil {
        session.stop()
        _ = finished.wait(timeout: deadline)
    }

    let result = terminal.withLock { $0 }
    let reason = failure ?? result?.failure?.rawValue ?? "unexpectedEnd"
    let sent = result?.sentFrames ?? 0
    print(#"{"rendered":\#(rendered),"sent":\#(sent),"reason":"\#(reason)"}"#)
    guard failure == nil, let result, sent > 0,
          result.startChannel == "Media control", result.pullChannel == "Media data",
          result.failure == .connectionLost || result.failure == .sendFailed,
          result.detail != "No video requests for 10 seconds",
          result.detail?.hasSuffix("Write stalled") != true else { return 1 }
    return 0
}

private func main(_ args: [String]) -> Int32 {
    // Independent backstop if a synchronous render or framework call hangs.
    let deadline = DispatchTime.now() + .seconds(40)
    let watchdog = DispatchSource.makeTimerSource(queue: .global())
    watchdog.schedule(deadline: deadline)
    watchdog.setEventHandler { _exit(1) }
    watchdog.resume()
    defer { watchdog.cancel() }

    do {
        if args.count == 2, args[0] == "--sample", args[1].lowercased().hasSuffix(".png") {
            try sample(args[1])
            return 0
        }
        guard args.count == 5, let mode = Mode(rawValue: args[0]) else {
            print("Usage: Nav0Probe <live|freeze|disconnect> <wake> <pxc> <control> <data> | --sample <file.png>")
            return 1
        }
        return try run(mode, ports: args.dropFirst().compactMap { UInt16($0) }, deadline: deadline)
    } catch {
        print(#"{"rendered":0,"sent":0,"reason":"setupFailed"}"#)
        return 1
    }
}

exit(main(Array(CommandLine.arguments.dropFirst())))
