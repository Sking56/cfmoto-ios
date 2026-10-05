import XCTest

final class LaunchTests: XCTestCase {
    @MainActor
    func testLaunchShowsPrototypeStatus() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["startCapture"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["stopCapture"].isEnabled)
        assertUnavailableSimulator(app)
        keepScreenshot(app, name: "capture-probe-portrait")
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Research prototype"].exists)
        XCTAssertTrue(app.staticTexts["Bike projection is not available."].exists)
    }

    @MainActor
    func testLandscapeKeepsCaptureControlsAccessible() {
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["startCapture"].waitForExistence(timeout: 5))
        XCUIDevice.shared.orientation = .landscapeLeft
        let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            app.frame.width > app.frame.height
        }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 5), .completed)
        XCTAssertTrue(app.buttons["stopCapture"].exists)
        XCTAssertTrue(app.segmentedControls["captureScope"].exists)
        XCTAssertTrue(app.frame.contains(app.buttons["stopCapture"].frame))
        XCTAssertTrue(app.frame.contains(app.segmentedControls["captureScope"].frame))
        keepScreenshot(app, name: "capture-probe-landscape")
    }

    @MainActor
    func testSourceChoiceDoesNotStartCapture() {
        let app = XCUIApplication()
        app.launch()
        let picker = app.segmentedControls["captureScope"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.buttons["Current App"].tap()
        XCTAssertTrue(picker.buttons["Current App"].isSelected)
        XCTAssertFalse(app.buttons["stopCapture"].isEnabled)
        assertUnavailableSimulator(app)
    }

    @MainActor
    func testLANChoiceDoesNotStartCaptureOrTransmit() {
        let app = XCUIApplication()
        app.launch()
        let picker = app.segmentedControls["captureMode"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(picker.buttons["Metadata"].isSelected)
        picker.buttons["LAN Receiver"].tap()
        XCTAssertTrue(app.secureTextFields["receiverCode"].exists)
        XCTAssertFalse(app.buttons["startCapture"].isEnabled)
        XCTAssertFalse(app.buttons["stopCapture"].isEnabled)
        keepScreenshot(app, name: "capture-receiver-portrait")
        app.staticTexts["Encoder resets"].tap()
        app.staticTexts["Reset operation"].tap()
        XCTAssertTrue(app.staticTexts["Encoder resets"].isHittable)
        XCTAssertTrue(app.staticTexts["Reset operation"].isHittable)
        keepScreenshot(app, name: "capture-recovery-counters-portrait")
        app.swipeDown()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in app.frame.width > app.frame.height }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 5), .completed)
        XCTAssertTrue(app.frame.contains(app.buttons["stopCapture"].frame))
        keepScreenshot(app, name: "capture-receiver-landscape")
        app.staticTexts["Encoder resets"].tap()
        app.staticTexts["Reset operation"].tap()
        XCTAssertTrue(app.staticTexts["Encoder resets"].isHittable)
        XCTAssertTrue(app.staticTexts["Reset operation"].isHittable)
        XCTAssertTrue(app.frame.contains(app.buttons["stopCapture"].frame))
        keepScreenshot(app, name: "capture-recovery-counters-landscape")
        app.swipeDown()
        XCUIDevice.shared.orientation = .portrait
        picker.buttons["Metadata"].tap()
        XCTAssertFalse(app.secureTextFields["receiverCode"].exists)
        assertUnavailableSimulator(app)
    }

    @MainActor
    private func assertUnavailableSimulator(_ app: XCUIApplication) {
        #if targetEnvironment(simulator)
        XCTAssertTrue(app.staticTexts["Capture unavailable on this device"].exists)
        XCTAssertFalse(app.buttons["startCapture"].isEnabled)
        XCTAssertEqual(app.staticTexts["frameCount"].label, "0")
        XCTAssertEqual(app.staticTexts["captureDimensions"].label, "Not observed")
        XCTAssertEqual(app.staticTexts["capturePixelFormat"].label, "Not observed")
        #endif
    }

    @MainActor
    private func keepScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
