import Foundation
import XCTest
@testable import OpenCFMotoCaptureState

final class CaptureStateTests: XCTestCase {
    func testCancellationRejectsStartEvenAfterPreparation() {
        let admission = CaptureStartAdmission()
        XCTAssertFalse(admission.isCancelled)
        admission.cancel()
        var submitted = false
        XCTAssertFalse(admission.submit { submitted = true })
        XCTAssertFalse(submitted)
    }

    func testSubmittedStartCanBeCancelledForSubsequentTeardown() {
        let admission = CaptureStartAdmission()
        var submitted = false
        XCTAssertTrue(admission.submit { submitted = true })
        admission.cancel()
        XCTAssertTrue(submitted)
        XCTAssertTrue(admission.isCancelled)
        XCTAssertFalse(admission.submit { XCTFail("Unexpected second submission") })
    }

    func testQueuedDeadlineCannotInvalidateCompletedOrNewOperation() {
        var deadline = CaptureDeadline()
        let start = deadline.arm()
        XCTAssertTrue(deadline.accepts(start))
        deadline.cancel()
        XCTAssertFalse(deadline.accepts(start))
        let stop = deadline.arm()
        XCTAssertFalse(deadline.accepts(start))
        XCTAssertTrue(deadline.accepts(stop))
        deadline.cancel()
        XCTAssertFalse(deadline.accepts(stop))
    }

    func testCaptureRequiresFreshSelectionAndStartCompletion() {
        var state = CaptureState()
        XCTAssertFalse(state.started(0))
        let token = state.request(.fullDisplay)!
        XCTAssertEqual(state.phase, .selecting)
        XCTAssertNil(state.request(.currentApplication))
        XCTAssertFalse(state.started(token))
        XCTAssertTrue(state.selected(token))
        XCTAssertFalse(state.selected(token))
        XCTAssertEqual(state.phase, .starting)
        XCTAssertTrue(state.started(token))
        XCTAssertEqual(state.phase, .capturing)
    }

    func testStopInvalidatesPendingStartAndWaitsForResourceSettlement() {
        var state = CaptureState()
        let token = state.request(.fullDisplay)!
        XCTAssertTrue(state.selected(token))
        let stopped = state.stop()
        XCTAssertGreaterThan(stopped, token)
        XCTAssertFalse(state.started(token))
        XCTAssertNil(state.request(.fullDisplay))
        state.settled(token)
        XCTAssertEqual(state.phase, .stopping)
        state.settled(stopped)
        XCTAssertEqual(state.phase, .idle)
        XCTAssertNotNil(state.request(.fullDisplay))
    }

    func testCancelledPickerCannotAuthorizeFutureAttempt() {
        var state = CaptureState()
        let cancelled = state.request(.fullDisplay)!
        state.cancelled(cancelled)
        XCTAssertEqual(state.phase, .idle)
        let next = state.request(.currentApplication)!
        XCTAssertGreaterThan(next, cancelled)
        XCTAssertEqual(state.scope, .currentApplication)
        state.cancelled(cancelled)
        XCTAssertFalse(state.selected(cancelled))
        XCTAssertEqual(state.phase, .selecting)
    }

    func testTimeoutCannotReleaseUncertainResource() {
        var state = CaptureState()
        let token = state.request(.fullDisplay)!
        _ = state.selected(token)
        state.failed(token, resourcePending: true)
        XCTAssertEqual(state.phase, .blocked)
        XCTAssertNil(state.request(.fullDisplay))
        XCTAssertFalse(state.started(token))
        state.settled(token)
        XCTAssertEqual(state.phase, .blocked)
        state.settled(state.generation)
        XCTAssertEqual(state.phase, .failed)
        XCTAssertNotNil(state.request(.fullDisplay))
    }

    func testPickerFailureAndStopNeverAutoRestart() {
        var state = CaptureState()
        let token = state.request(.fullDisplay)!
        state.failed(token, resourcePending: false)
        XCTAssertEqual(state.phase, .failed)
        XCTAssertFalse(state.selected(token))
        _ = state.stop()
        XCTAssertEqual(state.phase, .idle)
        XCTAssertFalse(state.started(token))
    }

    func testMetadataRejectsIncompleteInvalidAndNonIncreasingPTS() {
        let metrics = CaptureMetrics()
        metrics.begin(1)
        metrics.observe(CaptureFrameMetadata(complete: false, valid: true), generation: 1)
        metrics.observe(CaptureFrameMetadata(complete: true, valid: false), generation: 1)
        metrics.observe(frame(1), generation: 1)
        metrics.observe(frame(1), generation: 1)
        metrics.observe(frame(.nan), generation: 1)
        metrics.observe(frame(2), generation: 1)
        let value = metrics.snapshot()
        XCTAssertEqual(value.frames, 2)
        XCTAssertEqual(value.incomplete, 1)
        XCTAssertEqual(value.invalid, 3)
        XCTAssertEqual(value.width, 800)
        XCTAssertEqual(value.height, 384)
        XCTAssertEqual(value.presentationTime, 2)
        XCTAssertEqual(value.orientation, 1)
    }

    func testStoppedAndStaleCallbacksDoNotAffectNewGeneration() {
        let metrics = CaptureMetrics()
        metrics.begin(1); metrics.observe(frame(1), generation: 1); metrics.end()
        let stopped = metrics.snapshot()
        metrics.observe(frame(2), generation: 1)
        XCTAssertEqual(metrics.snapshot(), stopped)
        metrics.begin(2)
        metrics.observe(frame(5), generation: 1)
        metrics.end(generation: 1)
        metrics.observe(frame(1), generation: 2)
        XCTAssertEqual(metrics.snapshot().frames, 1)
    }

    func testResetClearsPriorMetadataBeforeNewConsent() {
        let metrics = CaptureMetrics()
        metrics.begin(1); metrics.observe(frame(1), generation: 1)
        metrics.reset()
        metrics.observe(frame(2), generation: 1)
        XCTAssertEqual(metrics.snapshot(), CaptureSnapshot())
    }

    func testTerminalStopBeforeBeginCannotReopenThatGeneration() {
        let metrics = CaptureMetrics()
        metrics.end(generation: 1)
        XCTAssertFalse(metrics.begin(1))
        metrics.observe(frame(1), generation: 1)
        XCTAssertEqual(metrics.snapshot(), CaptureSnapshot())
        XCTAssertTrue(metrics.begin(2))
        metrics.end(generation: 1)
        metrics.observe(frame(1), generation: 2)
        XCTAssertEqual(metrics.snapshot().frames, 1)
        metrics.end(generation: 2)
        XCTAssertFalse(metrics.begin(2))
        XCTAssertFalse(metrics.begin(1))
        metrics.observe(frame(2), generation: 2)
        XCTAssertEqual(metrics.snapshot().frames, 1)
    }

    func testConcurrentMetadataUpdatesRemainAccountedAndBounded() {
        let metrics = CaptureMetrics()
        metrics.begin(1)
        DispatchQueue.concurrentPerform(iterations: 1000) { index in
            metrics.observe(CaptureFrameMetadata(complete: true, valid: true, width: 800, height: 384,
                presentationTime: Double(index)), generation: 1)
        }
        let value = metrics.snapshot()
        XCTAssertGreaterThan(value.frames, 0)
        XCTAssertEqual(value.frames + value.invalid, 1000)
        XCTAssertEqual(value.presentationTime, 999)
    }

    private func frame(_ pts: Double) -> CaptureFrameMetadata {
        CaptureFrameMetadata(complete: true, valid: true, width: 800, height: 384,
                             pixelFormat: 0x42475241, presentationTime: pts, orientation: 1)
    }
}
