import XCTest

final class LaunchTests: XCTestCase {
    @MainActor
    func testSimulatorPatternSetupDoesNotAutostart() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        scrollToVisible(app, elements: [app.textFields["patternHost"], app.buttons["startPattern"]])
        XCTAssertFalse(app.buttons["startPattern"].isEnabled)
        XCTAssertFalse(app.buttons["stopPattern"].isEnabled)
        app.textFields["patternHost"].tap()
        app.textFields["patternHost"].typeText("127.0.0.1")
        XCTAssertTrue(app.buttons["dismissPatternKeyboard"].waitForExistence(timeout: 5))
        app.buttons["dismissPatternKeyboard"].tap()
        scrollToVisible(app, elements: [app.buttons["startPattern"], app.buttons["stopPattern"]])
        XCTAssertTrue(app.buttons["startPattern"].isEnabled)
        XCTAssertFalse(app.buttons["stopPattern"].isEnabled)
        keepScreenshot(app, name: "easyconnect-pattern-setup")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        scrollToVisible(app, elements: [app.buttons["startPattern"], app.buttons["stopPattern"]])
        keepScreenshot(app, name: "easyconnect-pattern-setup-landscape")
    }

    @MainActor
    func testLaunchShowsPrototypeStatus() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["startCapture"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["stopCapture"].isEnabled)
        assertUnavailableSimulator(app)
        keepScreenshot(app, name: "capture-probe-portrait")
        scrollToVisible(app, elements: [app.staticTexts["Research prototype"], app.staticTexts["Bike projection is not available."]])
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
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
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
        scrollToVisible(app, elements: [app.staticTexts["Encoder resets"], app.staticTexts["Reset operation"]])
        keepScreenshot(app, name: "capture-recovery-counters-portrait")
        scrollToVisible(app, elements: [app.staticTexts["Layout revision"], app.staticTexts["Orientations seen"]])
        keepScreenshot(app, name: "capture-layout-counters-portrait")
        scrollToVisible(app, elements: [app.staticTexts["Upright pixels"], app.staticTexts["Fit scale"]])
        keepScreenshot(app, name: "capture-fit-counters-portrait")
        scrollToVisible(app, elements: [picker], towardTop: true)
        XCUIDevice.shared.orientation = .landscapeLeft
        let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in app.frame.width > app.frame.height }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 5), .completed)
        XCTAssertTrue(app.frame.contains(app.buttons["stopCapture"].frame))
        keepScreenshot(app, name: "capture-receiver-landscape")
        scrollToVisible(app, elements: [app.staticTexts["Encoder resets"], app.staticTexts["Reset operation"]])
        XCTAssertTrue(app.frame.contains(app.buttons["stopCapture"].frame))
        keepScreenshot(app, name: "capture-recovery-counters-landscape")
        scrollToVisible(app, elements: [app.staticTexts["Layout revision"], app.staticTexts["Orientations seen"]])
        keepScreenshot(app, name: "capture-layout-counters-landscape")
        scrollToVisible(app, elements: [app.staticTexts["Upright pixels"], app.staticTexts["Fit scale"]])
        keepScreenshot(app, name: "capture-fit-counters-landscape")
        XCUIDevice.shared.orientation = .portrait
        scrollToVisible(app, elements: [picker], towardTop: true)
        picker.buttons["Metadata"].tap()
        XCTAssertFalse(app.secureTextFields["receiverCode"].exists)
        assertUnavailableSimulator(app)
    }

    @MainActor
    private func scrollToVisible(_ app: XCUIApplication, elements: [XCUIElement], towardTop: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        // LabeledContent's child labels are non-hittable even when their rows are visible.
        let form = app.collectionViews.firstMatch
        for attempt in 0...10 {
            let top = app.navigationBars.firstMatch.frame.maxY + 4
            let viewport = CGRect(x: app.frame.minX, y: top, width: app.frame.width, height: app.frame.maxY - top - 34)
            if elements.allSatisfy({ $0.exists && !$0.frame.isEmpty && viewport.contains($0.frame) }) { return }
            guard attempt < 10 else { break }
            let above = elements.allSatisfy(\.exists) ? elements.contains { $0.frame.minY < viewport.minY } : towardTop
            let start = form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.45 : 0.7))
            let end = form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.65 : 0.5))
            start.press(forDuration: 0.1, thenDragTo: end)
        }
        XCTFail("Requested rows did not fit below the navigation bar", file: file, line: line)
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
