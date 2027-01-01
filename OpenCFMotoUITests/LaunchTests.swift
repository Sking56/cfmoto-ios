import XCTest

private func scrollsTowardTop(_ frames: [CGRect], viewport: CGRect, defaultValue: Bool) -> Bool {
    let known = frames.filter { !$0.isEmpty }
    return known.isEmpty ? defaultValue : known.contains { $0.minY < viewport.minY }
}

final class LaunchTests: XCTestCase {
    #if targetEnvironment(simulator)
    @MainActor
    func testDiagnosticsPreviewAndClear() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-diagnosticsPreviewFixture"]
        app.launch()
        open("openDiagnostics", in: app)
        let export = app.buttons["exportMirrorDiagnostics"]
        scrollToVisible(app, elements: [export])
        export.tap()
        let json = app.staticTexts["mirrorDiagnosticsJSON"]
        XCTAssertTrue(json.waitForExistence(timeout: 5))
        let report = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.label.utf8)) as? [String: Any])
        XCTAssertEqual(report["state"] as? String, "Stopped")
        XCTAssertEqual(report["schemaVersion"] as? Int, 1)
        XCTAssertTrue(app.buttons["Share JSON"].exists)
        app.buttons["closeDiagnosticsPreview"].tap()
        let clear = app.buttons["clearMirrorDiagnostics"]
        scrollToVisible(app, elements: [clear])
        clear.tap()
        XCTAssertFalse(export.exists)
    }
    #endif

    func testScrollDirectionIgnoresVirtualizedEmptyFrames() {
        let viewport = CGRect(x: 0, y: 60, width: 400, height: 600)
        let below = CGRect(x: 20, y: 900, width: 360, height: 40)
        let above = CGRect(x: 20, y: 20, width: 360, height: 40)
        XCTAssertFalse(scrollsTowardTop([.zero, below], viewport: viewport, defaultValue: false))
        XCTAssertTrue(scrollsTowardTop([.zero, above], viewport: viewport, defaultValue: false))
        XCTAssertFalse(scrollsTowardTop([.zero], viewport: viewport, defaultValue: false))
        XCTAssertTrue(scrollsTowardTop([.zero], viewport: viewport, defaultValue: true))
    }

    #if targetEnvironment(simulator)
    @MainActor
    func testHomeScanUnavailableDoesNotJoinOrShare() {
        let app = XCUIApplication()
        app.launch()
        let scan = app.buttons["scanQR"]
        XCTAssertTrue(scan.waitForExistence(timeout: 5))
        scrollToVisible(app, elements: [scan])
        XCTAssertFalse(app.buttons["homeJoinWiFi"].exists)
        keepScreenshot(app, name: "home-scan-ready")
        scan.tap()
        XCTAssertTrue(app.staticTexts["QR scanning unavailable on this device"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["homeJoinWiFi"].exists)
        assertMirrorUnavailable(app)
        XCTAssertTrue(app.descendants(matching: .any)["homeWiFiStatus"].exists)
        keepScreenshot(app, name: "home-scan-unavailable")
        open("openPairing", in: app)
        XCTAssertTrue(app.secureTextFields["pairingURL"].waitForExistence(timeout: 5))
    }
    #endif

    @MainActor
    func testPairingImportIsLocalAndUnsupportedModeDoesNotEnableJoining() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication(); app.launch()
        open("openPairing", in: app)
        XCTAssertTrue(app.secureTextFields["pairingURL"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["joinBikeWiFi"].isEnabled)
        XCTAssertFalse(app.buttons["stopWiFiCheck"].isEnabled)
        let qr = "https://pairing.example.invalid/?ssid=SYNTHETIC-AP&pwd=fixture-only-0001&auth=wpa2-psk&action=8"
        app.secureTextFields["pairingURL"].tap(); app.secureTextFields["pairingURL"].typeText(qr)
        app.buttons["dismissPairingKeyboard"].tap(); app.buttons["importPairing"].tap()
        XCTAssertTrue(app.staticTexts["Pairing network mode is not supported"].exists)
        XCTAssertFalse(app.buttons["joinBikeWiFi"].isEnabled)
        XCTAssertFalse(app.buttons["importPairing"].isEnabled)
        keepScreenshot(app, name: "pairing-unsupported-mode")
    }

    @MainActor
    func testDiagnosticDurationSelectionDoesNotStartSharing() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        open("openDiagnostics", in: app)
        let duration = app.buttons["mirrorDuration"]
        scrollToVisible(app, elements: [duration])
        XCTAssertTrue(duration.value as? String == "Until stopped" || duration.label.contains("Until stopped"))
        duration.tap()
        for label in ["1 min", "5 min", "15 min", "30 min"] {
            XCTAssertTrue(app.buttons[label].exists)
        }
        app.buttons["30 min"].tap()
        XCTAssertTrue(duration.value as? String == "30 min" || duration.label.contains("30 min"))
        duration.tap()
        app.buttons["Until stopped"].tap()
        XCTAssertTrue(duration.value as? String == "Until stopped" || duration.label.contains("Until stopped"))
        XCTAssertFalse(app.buttons["mirrorDisplay"].exists)
        backToSettings(from: "Mirroring diagnostics", in: app)
        app.buttons["closeWorkspace"].tap()
        assertMirrorUnavailable(app)
    }

    @MainActor
    func testRecoverySettingDoesNotStartSharing() {
        let app = XCUIApplication()
        app.launch()
        open("openSettings", in: app)
        let recovery = app.buttons["mirrorRecovery"]
        scrollToVisible(app, elements: [recovery])
        XCTAssertTrue(recovery.exists)
        XCTAssertEqual(recovery.value as? String, "Off")
        keepScreenshot(app, name: "settings-ready")
        for value in ["On", "Off"] {
            recovery.tap()
            let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: recovery)
            XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 3), .completed)
            XCTAssertFalse(app.buttons["exportMirrorDiagnostics"].exists)
        }
        app.buttons["closeWorkspace"].tap()
        assertMirrorUnavailable(app)
    }

    @MainActor
    func testPairingAPImportAndLandscapeRemainIdleWithoutSimulatorWiFi() {
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication(); app.launch()
        open("openPairing", in: app)
        XCTAssertTrue(app.secureTextFields["pairingURL"].waitForExistence(timeout: 5))
        let qr = "https://pairing.example.invalid/?ssid=SYNTHETIC-AP&pwd=fixture-only-0001&auth=wpa2-psk&action=9"
        app.secureTextFields["pairingURL"].tap(); app.secureTextFields["pairingURL"].typeText(qr)
        app.buttons["dismissPairingKeyboard"].tap(); app.buttons["importPairing"].tap()
        XCTAssertTrue(app.staticTexts["pairingNetworkValue"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["pairingNetworkValue"].label, "SYNTHETIC-AP")
        app.buttons["closePairing"].tap()
        XCTAssertTrue(app.buttons["homeJoinWiFi"].waitForExistence(timeout: 5))
        let network = app.descendants(matching: .any)["homePairingNetwork"]
        XCTAssertTrue(network.waitForExistence(timeout: 5))
        XCTAssertTrue(network.label.contains("SYNTHETIC-AP") ||
                      (network.value as? String)?.contains("SYNTHETIC-AP") == true ||
                      network.staticTexts["SYNTHETIC-AP"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["homeWiFiStatus"].label.contains("Ready to join"))
        assertMirrorUnavailable(app)
        keepScreenshot(app, name: "home-pairing-ready")
        open("openPairing", in: app)
        app.textFields["bikeEndpoint"].tap(); app.textFields["bikeEndpoint"].typeText("192.168.50.2")
        app.buttons["dismissPairingKeyboard"].tap()
        XCTAssertEqual(app.staticTexts["wifiStatusValue"].label, "Idle")
        XCTAssertFalse(app.buttons["joinBikeWiFi"].isEnabled)
        XCTAssertFalse(app.buttons["forgetBikeWiFi"].isEnabled)
        keepScreenshot(app, name: "pairing-ap-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        scrollToVisible(app, elements: [app.buttons["joinBikeWiFi"], app.buttons["stopWiFiCheck"]])
        keepScreenshot(app, name: "pairing-ap-landscape")
        XCUIDevice.shared.orientation = .portrait
        scrollToVisible(app, elements: [app.buttons["clearPairing"]], towardTop: true)
        app.buttons["clearPairing"].tap()
        XCTAssertFalse(app.staticTexts["pairingNetworkValue"].exists)
        app.buttons["closePairing"].tap()
        assertMirrorUnavailable(app)
    }

    #if targetEnvironment(simulator)
    @MainActor
    func testPairingScannerUnavailableDoesNotRequestSharingOrStartConnection() {
        let app = XCUIApplication(); app.launch()
        open("openPairing", in: app)
        XCTAssertTrue(app.buttons["scanPairing"].waitForExistence(timeout: 5))
        app.buttons["scanPairing"].tap()
        XCTAssertTrue(app.staticTexts["QR scanning unavailable on this device"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["wifiStatusValue"].label, "Idle")
        XCTAssertFalse(app.buttons["joinBikeWiFi"].isEnabled)
    }
    #endif

    @MainActor
    func testSimulatorPatternSetupDoesNotAutostart() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        open("openDeveloperTools", in: app)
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
        scrollToVisible(app, elements: [app.buttons["startDashboardPattern"]])
        XCTAssertFalse(app.buttons["startDashboardPattern"].isEnabled)
    }

    @MainActor
    func testLaunchShowsPrototypeStatus() {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.navigationBars["OpenCFMoto"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["My bike"].exists)
        keepScreenshot(app, name: "home-ready")
        XCTAssertFalse(app.buttons["startCapture"].exists)
        XCTAssertFalse(app.buttons["startPattern"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["homeWiFiStatus"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["homeWiFiStatus"].label.contains("Pairing required"))
        XCTAssertFalse(app.buttons["homeJoinWiFi"].exists)
        assertMirrorUnavailable(app)
        scrollToVisible(app, elements: [app.buttons["openPairing"]])
        XCTAssertTrue(app.buttons["openPairing"].exists)
        XCTAssertTrue(app.buttons["openSettings"].exists)
        open("openSettings", in: app)
        keepScreenshot(app, name: "settings-home")
        for id in ["openDiagnostics", "openDeveloperTools", "openConnectionDetails"] {
            scrollToVisible(app, elements: [app.buttons[id]])
            XCTAssertTrue(app.buttons[id].exists)
        }
        app.buttons["closeWorkspace"].tap()
        open("openConnectionDetails", in: app)
        XCTAssertTrue(app.navigationBars["Connection Details"].waitForExistence(timeout: 5))
        backToSettings(from: "Connection Details", in: app)
        app.buttons["closeWorkspace"].tap()
        open("openDeveloperTools", in: app)
        XCTAssertTrue(app.navigationBars["Developer Tools"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["startCapture"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["stopCapture"].isEnabled)
        assertUnavailableSimulator(app)
        keepScreenshot(app, name: "capture-probe-portrait")
    }

    @MainActor
    func testLandscapeHomeKeepsMirrorAndWorkspaceReachable() {
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.navigationBars["OpenCFMoto"].waitForExistence(timeout: 5))
        XCUIDevice.shared.orientation = .landscapeLeft
        let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in app.frame.width > app.frame.height }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 5), .completed)
        for element in [app.buttons["scanQR"], app.buttons["openPairing"]] {
            scrollToVisible(app, elements: [element])
            XCTAssertTrue(element.exists)
        }
        XCTAssertTrue(app.buttons["openSettings"].isHittable)
        assertMirrorUnavailable(app)
    }

    @MainActor
    func testLandscapeKeepsCaptureControlsAccessible() {
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launch()
        open("openDeveloperTools", in: app)
        XCTAssertTrue(app.buttons["startCapture"].waitForExistence(timeout: 5))
        XCUIDevice.shared.orientation = .landscapeLeft
        let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            app.frame.width > app.frame.height
        }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 5), .completed)
        XCTAssertTrue(app.buttons["stopCapture"].exists)
        XCTAssertTrue(app.segmentedControls["captureScope"].exists)
        scrollToVisible(app, elements: [app.segmentedControls["captureScope"]])
        XCTAssertTrue(app.frame.contains(app.buttons["stopCapture"].frame))
        keepScreenshot(app, name: "capture-probe-landscape")
    }

    @MainActor
    func testSourceChoiceDoesNotStartCapture() {
        let app = XCUIApplication()
        app.launch()
        open("openDeveloperTools", in: app)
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
        open("openDeveloperTools", in: app)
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
    private func open(_ id: String, in app: XCUIApplication) {
        let button = app.buttons[id]
        let titles = ["openPairing": "Advanced Pairing", "openSettings": "Settings", "openDiagnostics": "Mirroring diagnostics",
                      "openDeveloperTools": "Developer Tools", "openConnectionDetails": "Connection Details"]
        guard let title = titles[id] else { XCTFail("Unknown workspace"); return }
        if ["openDiagnostics", "openDeveloperTools", "openConnectionDetails"].contains(id),
           !app.navigationBars["Settings"].exists {
            open("openSettings", in: app)
        }
        if id != "openSettings" { scrollToVisible(app, elements: [button]) }
        button.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10), "Workspace did not open")
    }

    @MainActor
    private func backToSettings(from title: String, in app: XCUIApplication) {
        app.navigationBars[title].buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func assertMirrorUnavailable(_ app: XCUIApplication) {
        let mirror = app.buttons["mirrorDisplay"]
        XCTAssertTrue(!mirror.exists || !mirror.isEnabled)
    }

    @MainActor
    private func scrollToVisible(_ app: XCUIApplication, elements: [XCUIElement], towardTop: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        // Check each row independently because landscape cannot show all rows together.
        for element in elements {
            scrollToVisible(app, element: element, towardTop: towardTop, file: file, line: line)
        }
    }

    @MainActor
    private func scrollToVisible(_ app: XCUIApplication, element: XCUIElement, towardTop: Bool, file: StaticString, line: UInt) {
        let container = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
        for attempt in 0...10 {
            let top = app.navigationBars.firstMatch.frame.maxY + 4
            let viewport = CGRect(x: app.frame.minX, y: top, width: app.frame.width, height: app.frame.maxY - top - 34)
            if element.exists && !element.frame.isEmpty && viewport.contains(element.frame) { return }
            guard attempt < 10 else { break }
            // Virtualized offscreen rows may exist with zero frames; zero origins do not mean "above".
            let above = scrollsTowardTop(element.exists ? [element.frame] : [],
                                        viewport: viewport, defaultValue: towardTop)
            // Drag vertically beside the fields so text selection and segmented controls do not consume it.
            let landscape = app.frame.width > app.frame.height
            let inset: CGFloat = landscape ? 0.115 : 0.5
            let start = container.coordinate(withNormalizedOffset: CGVector(dx: inset, dy: landscape ? (above ? 0.52 : 0.84) : (above ? 0.45 : 0.7)))
            let end = container.coordinate(withNormalizedOffset: CGVector(dx: inset, dy: landscape ? (above ? 0.84 : 0.52) : (above ? 0.65 : 0.5)))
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
