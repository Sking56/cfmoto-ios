import AppKit
import CoreImage
import CoreVideo
import Foundation

// One replaceable pixel buffer, not a dispatch task or retained history per decoded frame.
final class PreviewMailbox: @unchecked Sendable {
    private let lock = NSLock()
    private var image: CVPixelBuffer?
    private var completion: Int32?
    private var closed = false

    func offer(_ buffer: CVPixelBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard !closed, completion == nil else { return }
        image = buffer
    }

    func take() -> (CVPixelBuffer?, Int32?) {
        lock.lock(); defer { lock.unlock() }
        let next = image
        image = nil
        return (next, completion)
    }

    func finish(_ status: Int32) {
        lock.lock(); defer { lock.unlock() }
        guard !closed, completion == nil else { return }
        completion = status
        if status != 0 { image = nil }
    }

    func close() {
        lock.lock(); defer { lock.unlock() }
        closed = true; image = nil; completion = nil
    }
}

@MainActor
final class PreviewImageView: NSImageView {
    private let height: Int
    private let context = CIContext(options: [.cacheIntermediates: false])

    init(height: Int = 384) {
        self.height = height
        super.init(frame: NSRect(x: 0, y: 0, width: 800, height: CGFloat(height)))
        imageScaling = .scaleProportionallyUpOrDown
        imageAlignment = .alignCenter
        setAccessibilityLabel("Live capture")
        setAccessibilityIdentifier("capturePreview")
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill(); bounds.fill()
        super.draw(dirtyRect)
    }

    func show(_ buffer: CVPixelBuffer) throws {
        guard CVPixelBufferGetWidth(buffer) == 800, CVPixelBufferGetHeight(buffer) == height,
              CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA else { throw InspectionError.malformed }
        let source = CIImage(cvPixelBuffer: buffer)
        guard let rendered = context.createCGImage(source, from: source.extent) else { throw InspectionError.missingImage }
        image = NSImage(cgImage: rendered, size: NSSize(width: 800, height: CGFloat(height)))
    }

    func clear() { image = nil; context.clearCaches(); needsDisplay = true; displayIfNeeded() }
}

@MainActor
final class LivePreview: NSObject, NSWindowDelegate, NSApplicationDelegate {
    let canvas: PreviewImageView
    private(set) var window: NSWindow?
    private let mailbox: PreviewMailbox
    private let finished: (Int32) -> Void
    private var timer: Timer?
    private var closed = false

    init(mailbox: PreviewMailbox, height: Int = 384, finished: @escaping (Int32) -> Void) {
        self.canvas = PreviewImageView(height: height)
        self.mailbox = mailbox; self.finished = finished
        super.init()
    }

    func start(visible: Bool = true) {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.delegate = self
        let menu = NSMenu()
        let appItem = NSMenuItem()
        let commands = NSMenu()
        commands.addItem(withTitle: "Quit OpenCFMoto Receiver", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = commands; menu.addItem(appItem); app.mainMenu = menu
        let window = NSWindow(contentRect: canvas.frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "OpenCFMoto Receiver - 800 x \(Int(canvas.frame.height))"
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 400, height: 192)
        window.backgroundColor = .black
        window.contentView = canvas
        window.delegate = self
        window.center()
        self.window = window
        if visible { window.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true) }
        let timer = Timer(timeInterval: 1.0 / 30, target: self, selector: #selector(refresh), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @objc func refresh() {
        guard !closed else { return }
        let (image, completion) = mailbox.take()
        if let image {
            do { try canvas.show(image) }
            catch { shutdown(1); return }
        }
        if let completion { shutdown(completion) }
    }

    func shutdown(_ status: Int32) {
        guard !closed else { return }
        closed = true
        timer?.invalidate(); timer = nil
        mailbox.close(); canvas.clear()
        window?.orderOut(nil); window?.delegate = nil; window = nil
        NSApplication.shared.delegate = nil
        finished(status)
    }

    func windowWillClose(_ notification: Notification) { shutdown(2) }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        shutdown(2)
        return .terminateCancel
    }
}
