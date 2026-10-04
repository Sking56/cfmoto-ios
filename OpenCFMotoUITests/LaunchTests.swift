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
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["startCapture"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["stopCapture"].exists)
        XCTAssertTrue(app.segmentedControls["captureScope"].exists)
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
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
