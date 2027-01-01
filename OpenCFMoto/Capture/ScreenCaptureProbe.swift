import Combine
import CoreMedia
import CoreVideo
import Foundation
#if canImport(ScreenCaptureKit)
import ScreenCaptureKit

private struct CaptureIssue: Sendable {
    let code: Int
    let userStopped: Bool
    init(_ error: Error) {
        let value = error as NSError
        code = value.code
        userStopped = value.domain == SCStreamError.errorDomain && value.code == SCStreamError.Code.userStopped.rawValue
    }
}

// The filter is transferred once to the main actor; no off-actor mutation/access.
private final class SelectedFilter: @unchecked Sendable {
    let filter: SCContentFilter
    init(_ filter: SCContentFilter) { self.filter = filter }
}

private final class PickerObserver: NSObject, SCContentSharingPickerObserver {
    let selected: @Sendable (SelectedFilter) -> Void
    let cancelled: @Sendable () -> Void
    let failed: @Sendable (CaptureIssue) -> Void
    init(selected: @escaping @Sendable (SelectedFilter) -> Void,
         cancelled: @escaping @Sendable () -> Void, failed: @escaping @Sendable (CaptureIssue) -> Void) {
        self.selected = selected; self.cancelled = cancelled; self.failed = failed
    }
    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        guard stream == nil else { return }
        selected(SelectedFilter(filter))
    }
    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        guard stream == nil else { return }
        cancelled()
    }
    func contentSharingPickerStartDidFailWithError(_ error: Error) { failed(CaptureIssue(error)) }
}

private final class CaptureOutput: NSObject, SCStreamOutput, SCStreamDelegate {
    let generation: UInt64
    let metrics: CaptureMetrics
    let video: CapturedVideoSession?
    let display: DashboardFrames?
    let stopped: @Sendable (CaptureIssue?) -> Void
    init(generation: UInt64, metrics: CaptureMetrics, video: CapturedVideoSession?, display: DashboardFrames?, stopped: @escaping @Sendable (CaptureIssue?) -> Void) {
        self.generation = generation; self.metrics = metrics; self.video = video; self.display = display; self.stopped = stopped
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen else { return }
        guard CMSampleBufferIsValid(sampleBuffer), CMSampleBufferDataIsReady(sampleBuffer),
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let first = attachments.first, let status = first[.status] as? NSNumber else {
            metrics.observe(CaptureFrameMetadata(complete: false, valid: false), generation: generation)
            return
        }
        if let display, [SCFrameStatus.blank, .suspended, .stopped].contains(where: { $0.rawValue == status.intValue }) {
            display.stop()
            stopped(nil)
            return
        }
        guard status.intValue == SCFrameStatus.complete.rawValue else {
            metrics.observe(CaptureFrameMetadata(complete: false, valid: true), generation: generation)
            return
        }
        guard let image = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            metrics.observe(CaptureFrameMetadata(complete: true, valid: false), generation: generation)
            return
        }
        let layout = CaptureImageLayout.sampleBuffer(sampleBuffer, keys: CaptureLayoutKeys(
            orientation: SCStreamFrameInfo.videoOrientation.rawValue, contentRect: SCStreamFrameInfo.contentRect.rawValue,
            scaleFactor: SCStreamFrameInfo.scaleFactor.rawValue))
        let metadata = CaptureFrameMetadata(complete: true, valid: true,
            width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image),
            pixelFormat: CVPixelBufferGetPixelFormatType(image), planes: CVPixelBufferGetPlaneCount(image),
            presentationTime: CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds,
            orientation: layout.orientation)
        metrics.observe(metadata, generation: generation)
        display?.offer(image, time: CMSampleBufferGetPresentationTimeStamp(sampleBuffer), layout: layout)
        video?.offer(image, presentationTime: CMSampleBufferGetPresentationTimeStamp(sampleBuffer),
            layout: layout)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        metrics.end(generation: generation)
        display?.stop()
        video?.stop()
        stopped(CaptureIssue(error))
    }
}

@MainActor
final class ScreenCaptureProbe: ObservableObject {
    @Published private(set) var state = CaptureState()
    @Published private(set) var snapshot = CaptureSnapshot()
    @Published private(set) var issue: String?
    @Published private(set) var videoSnapshot = CaptureVideoSnapshot()
    let available = SCContentSharingPicker.shared.isAvailable
    private let metrics = CaptureMetrics()
    private let sampleQueue = DispatchQueue(label: "org.opencfmoto.capture-metadata")
    private var observer: PickerObserver?
    private var stream: SCStream?
    private var output: CaptureOutput?
    private var resourceID: UInt64?
    private var starting = false
    private var stopping = false
    private var stopRequested = false
    private var deadline: Timer?
    private var deadlineState = CaptureDeadline()
    private var receiverConfiguration: ReceiverConfiguration?
    private var video: CapturedVideoSession?
    private var videoResource: UInt64?
    private var display: DashboardFrames?
    private var displayOwner: WiFiConnectionModel?
    private var waitingForFrame: Task<Void, Never>?

    func startMirroring(to owner: WiFiConnectionModel) {
        guard canStart, let frames = owner.requestMirror(endSharing: { [weak self] in self?.stop() }) else { return }
        display = frames
        displayOwner = owner
        start(.fullDisplay)
    }

    private func endDisplay() {
        waitingForFrame?.cancel()
        waitingForFrame = nil
        guard let frames = display else { return }
        display = nil
        let owner = displayOwner
        displayOwner = nil
        frames.stop()
        owner?.displayEnded(frames)
    }

    private func awaitFirstFrame(_ frames: DashboardFrames) {
        waitingForFrame = Task { @MainActor [weak self] in
            for _ in 0..<100 {
                guard let self, self.display === frames, frames.active, !Task.isCancelled else { return }
                if frames.hasFrame {
                    self.displayOwner?.displayReady(frames)
                    return
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
            guard let self, self.display === frames else { return }
            self.issue = "No complete display frame"
            self.stop()
        }
    }

    var resourcesSettled: Bool { state.canStart && stream == nil && video == nil }
    var canStart: Bool { available && resourcesSettled }
    var canStop: Bool { [.selecting, .starting, .capturing].contains(state.phase) }

    func start(_ scope: CaptureScope, receiver: ReceiverConfiguration? = nil) {
        guard canStart, let token = state.request(scope) else { return }
        issue = nil; metrics.reset(); snapshot = CaptureSnapshot(); stopRequested = false
        receiverConfiguration = receiver; videoSnapshot = CaptureVideoSnapshot()
        let picker = SCContentSharingPicker.shared
        var configuration = SCContentSharingPickerConfiguration()
        configuration.showsMicrophoneControl = false
        configuration.showsCameraControl = false
        picker.defaultConfiguration = configuration
        let observer = PickerObserver(selected: { [weak self] filter in
            Task { @MainActor in self?.selected(filter, token: token) }
        }, cancelled: { [weak self] in
            Task { @MainActor in self?.cancelled(token) }
        }, failed: { [weak self] error in
            Task { @MainActor in self?.pickerFailed(error, token: token) }
        })
        self.observer = observer
        picker.add(observer)
        picker.isActive = true
        if scope == .fullDisplay { picker.present() }
        else { picker.presentForCurrentApplication() }
    }

    private func selected(_ selection: SelectedFilter, token: UInt64) {
        guard state.selected(token) else { return }
        removePicker()
        let configuration = SCStreamConfiguration()
        let highResolution = receiverConfiguration != nil || display != nil
        configuration.width = highResolution ? CapturedVideoSession.captureWidth : 800
        configuration.height = highResolution ? CapturedVideoSession.captureHeight : 384
        configuration.capturesAudio = false
        if let receiverConfiguration {
            do {
                video = try CapturedVideoSession(generation: token, configuration: receiverConfiguration, ended: { [weak self] reason in
                    Task { @MainActor in self?.videoEnded(reason, resource: token) }
                }, settled: { [weak self] in
                    Task { @MainActor in self?.videoSettled(resource: token) }
                })
                videoResource = token
            } catch {
                issue = "Video setup failed"; state.failed(token, resourcePending: false); self.receiverConfiguration = nil
                return
            }
        }
        self.receiverConfiguration = nil
        let output = CaptureOutput(generation: token, metrics: metrics, video: video, display: display) { [weak self] error in
            Task { @MainActor in
                guard let self, self.resourceID == token else { return }
                if let error { self.streamEnded(error, resource: token) }
                else { self.stop() }
            }
        }
        let stream = SCStream(filter: selection.filter, configuration: configuration, delegate: output)
        self.output = output; self.stream = stream; resourceID = token
        do { try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: sampleQueue) }
        catch {
            issue = "Output setup failed (\((error as NSError).code))"
            video?.stop()
            self.stream = nil; self.output = nil; resourceID = nil
            state.failed(token, resourcePending: false)
            endDisplay()
            return
        }
        starting = true
        armDeadline(resource: token)
        stream.startCapture { [weak self] error in
            let failure = error.map(CaptureIssue.init)
            Task { @MainActor in self?.started(failure, resource: token) }
        }
    }

    private func started(_ error: CaptureIssue?, resource: UInt64) {
        guard resourceID == resource else { return }
        starting = false; cancelDeadline()
        if let error {
            issue = "Capture start failed (\(error.code))"
            state.failed(state.generation, resourcePending: true)
            stopRequested = true
        }
        if stopRequested || state.generation != resource || state.phase != .starting { stopResource(resource); return }
        guard metrics.begin(resource) else {
            video?.stop()
            stopRequested = true; _ = state.stop(); stopResource(resource)
            return
        }
        if let video, !video.begin() { stopRequested = true; _ = state.stop(); stopResource(resource); return }
        _ = state.started(resource)
        if let display { awaitFirstFrame(display) }
    }

    func stop() {
        guard canStop else { return }
        _ = state.stop()
        endDisplay()
        video?.stop(); receiverConfiguration = nil
        metrics.end(); refresh(); removePicker(); stopRequested = true
        guard let resource = resourceID else { return }
        // A pending start must finish before stopping; new starts stay blocked.
        if !starting { stopResource(resource) }
    }

    private func stopResource(_ resource: UInt64) {
        endDisplay()
        video?.stop()
        guard resourceID == resource, let stream, !stopping else { return }
        stopping = true
        armDeadline(resource: resource)
        stream.stopCapture { [weak self] error in
            let failure = error.map(CaptureIssue.init)
            Task { @MainActor in self?.stopped(failure, resource: resource) }
        }
    }

    private func stopped(_ error: CaptureIssue?, resource: UInt64) {
        guard resourceID == resource else { return }
        cancelDeadline()
        if let error, !error.userStopped {
            issue = "Capture stop failed (\(error.code)); restart the app"
            state.failed(state.generation, resourcePending: true)
            return
        }
        releaseResource()
        state.settled(state.generation)
    }

    private func streamEnded(_ error: CaptureIssue, resource: UInt64) {
        guard resourceID == resource else { return }
        metrics.end(); refresh(); removePicker(); stopRequested = true
        video?.stop()
        if state.phase != .stopping && state.phase != .blocked { _ = state.stop() }
        endDisplay()
        if !error.userStopped {
            issue = "Capture ended (\(error.code))"
            state.failed(state.generation, resourcePending: starting)
        }
        if starting { return }
        releaseResource()
        state.settled(state.generation)
    }

    private func cancelled(_ token: UInt64) {
        guard state.generation == token, state.phase == .selecting else { return }
        state.cancelled(token); removePicker(); endDisplay()
        receiverConfiguration = nil
    }

    private func pickerFailed(_ error: CaptureIssue, token: UInt64) {
        guard state.generation == token, state.phase == .selecting else { return }
        issue = "Picker failed (\(error.code))"
        state.failed(token, resourcePending: false); removePicker(); endDisplay()
        receiverConfiguration = nil
    }

    private func armDeadline(resource: UInt64) {
        cancelDeadline()
        let token = deadlineState.arm()
        deadline = Timer.scheduledTimer(withTimeInterval: 15, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.resourceID == resource, self.deadlineState.accepts(token) else { return }
                self.cancelDeadline()
                self.metrics.end(); self.refresh(); self.stopRequested = true
                self.video?.stop()
                self.issue = "Capture operation timed out; restart the app"
                self.state.failed(self.state.generation, resourcePending: true)
                self.endDisplay()
            }
        }
    }

    private func releaseResource() {
        video?.stop()
        metrics.end(); refresh(); cancelDeadline()
        stream = nil; output = nil; resourceID = nil; starting = false; stopping = false
    }

    private func cancelDeadline() {
        deadlineState.cancel(); deadline?.invalidate(); deadline = nil
    }

    private func removePicker() {
        let picker = SCContentSharingPicker.shared
        if let observer { picker.remove(observer) }
        observer = nil; picker.isActive = false
    }

    private func videoEnded(_ reason: String, resource: UInt64) {
        guard resourceID == resource else { return }
        issue = reason
        if canStop { stop() }
    }

    private func videoSettled(resource: UInt64) {
        guard videoResource == resource else { return }
        videoSnapshot = video?.snapshot() ?? videoSnapshot
        video = nil; videoResource = nil
    }

    func refresh() { snapshot = metrics.snapshot(); if let video { videoSnapshot = video.snapshot() } }
}
#else
@MainActor
final class ScreenCaptureProbe: ObservableObject {
    @Published private(set) var state = CaptureState()
    @Published private(set) var snapshot = CaptureSnapshot()
    @Published private(set) var issue: String?
    @Published private(set) var videoSnapshot = CaptureVideoSnapshot()
    let available = false
    var resourcesSettled: Bool { state.canStart }
    var canStart: Bool { false }
    var canStop: Bool { false }
    func startMirroring(to owner: WiFiConnectionModel) {}
    func start(_ scope: CaptureScope, receiver: ReceiverConfiguration? = nil) {}
    func stop() {}
    func refresh() {}
}
#endif
