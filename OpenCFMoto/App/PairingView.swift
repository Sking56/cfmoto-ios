import AVFoundation
import SwiftUI
import VisionKit

struct PairingView: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var model: WiFiConnectionModel
    @ObservedObject var capture: ScreenCaptureProbe
    let workloadAvailable: Bool
    @State private var confirmMirror = false
    @State private var input = ""
    @State private var scanning = false
    @State private var requestingCamera = false
    @State private var cameraIssue: String?
    @State private var visible = false
    @State private var diagnosticsPreview: DiagnosticsPreview?
    #if DEBUG && targetEnvironment(simulator)
    @State private var fixtureCleared = false
    private var useDiagnosticsFixture: Bool {
        ProcessInfo.processInfo.arguments.contains("-diagnosticsPreviewFixture")
    }
    #endif
    @FocusState private var inputFocused: Bool
    @FocusState private var endpointFocused: Bool

    private var canMirror: Bool {
        scenePhase == .active && capture.canStart && model.canVerify && workloadAvailable && model.joinOnly
    }

    private var diagnosticsReport: MirrorReport? {
        #if DEBUG && targetEnvironment(simulator)
        if useDiagnosticsFixture {
            guard !fixtureCleared else { return nil }
            var report = MirrorReport()
            report.state = "Stopped"
            return report
        }
        #endif
        return model.report
    }

    private var canExportDiagnostics: Bool { !model.busy && capture.resourcesSettled }

    var body: some View {
        Form {
            Section {
                SecureField("Pairing URL", text: $input)
                    .focused($inputFocused).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .disabled(!model.canImport).accessibilityIdentifier("pairingURL")
                HStack {
                    Button { model.importPairing(input); input = ""; inputFocused = false } label: {
                        Label("Import", systemImage: "square.and.arrow.down")
                    }
                    .disabled(input.isEmpty || !model.canImport).accessibilityIdentifier("importPairing")
                    Spacer()
                    Button { requestScanner() } label: { Image(systemName: "qrcode.viewfinder") }
                        .disabled(!model.canImport || requestingCamera)
                        .accessibilityLabel("Scan Pairing QR").accessibilityIdentifier("scanPairing")
                        .help("Scan Pairing QR")
                    Button { model.clearPairing(); input = "" } label: { Image(systemName: "trash") }
                        .disabled((!model.hasPairing && model.authenticationHint == nil) || !model.canImport)
                        .accessibilityLabel("Clear Pairing").accessibilityIdentifier("clearPairing")
                        .help("Clear Pairing")
                }.buttonStyle(.borderless)
                if let ssid = model.pairedSSID, !(model.mirrorTest && model.busy) {
                    LabeledContent { Text(ssid).accessibilityIdentifier("pairingNetworkValue") } label: { Text("Network") }
                    LabeledContent("Mode", value: "Ordinary AP")
                    LabeledContent("Security", value: "WPA personal")
                }
                if let hint = model.authenticationHint {
                    LabeledContent("QR authentication", value: hint)
                        .accessibilityIdentifier("pairingAuthenticationHint")
                }
                if let cameraIssue { Text(cameraIssue).foregroundStyle(.red) }
            } header: { Text("Pairing") } footer: {
                Text("The pairing URL is processed locally and is not saved by OpenCFMoto. Joining allows iOS to store the Wi-Fi credentials.")
            }
            Section {
                TextField("Dashboard IPv4 address (optional)", text: $model.endpointInput)
                    .focused($endpointFocused).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .keyboardType(.decimalPad).disabled(model.busy).accessibilityIdentifier("bikeEndpoint")
                if !model.joinOnly { LabeledContent("Port", value: "10930") }
                LabeledContent { Text(model.phase.rawValue).accessibilityIdentifier("wifiStatusValue") } label: { Text("Check") }
                if model.busy {
                    LabeledContent {
                        Text(model.startedAt, style: .timer).monospacedDigit()
                    } label: { Label("Elapsed", systemImage: "timer") }
                }
                LabeledContent("App Wi-Fi configuration", value: model.ownsConfiguration ? "Present" : "Not confirmed")
                HStack {
                    Button { inputFocused = false; endpointFocused = false; model.connect() } label: {
                        Label(model.joinOnly ? "Join Wi-Fi" : "Join & Check", systemImage: "wifi")
                    }
                    .disabled(!model.canConnect || !workloadAvailable).accessibilityIdentifier("joinBikeWiFi")
                    Spacer()
                    if !model.mirrorTest || !model.busy {
                        Button { model.stop() } label: { Image(systemName: "stop.fill") }
                            .disabled(!model.canStop).tint(.red)
                            .accessibilityLabel("Stop Wi-Fi Check").accessibilityIdentifier("stopWiFiCheck")
                            .help("Stop Wi-Fi Check")
                    }
                }.buttonStyle(.borderless)
                Button { inputFocused = false; endpointFocused = false; model.verifyCurrentWiFi() } label: {
                    Label("Verify Current Wi-Fi", systemImage: "checkmark.circle")
                }
                .disabled(!model.canVerify || !workloadAvailable).accessibilityIdentifier("verifyCurrentWiFi")
                Button { inputFocused = false; endpointFocused = false; model.findDashboard() } label: {
                    Label("Find Dashboard", systemImage: "magnifyingglass")
                }
                .disabled(!model.canVerify || !workloadAvailable || !model.joinOnly)
                .accessibilityIdentifier("findDashboard")
                Button { model.forgetConfiguration() } label: { Label("Forget App Configuration", systemImage: "wifi.slash") }
                    .disabled(!model.canForget || !workloadAvailable).accessibilityIdentifier("forgetBikeWiFi")
                if !model.available { Text("Wi-Fi joining unavailable on this device").foregroundStyle(.secondary) }
                if let issue = model.issue { Text(issue.rawValue).foregroundStyle(.red).accessibilityIdentifier("wifiIssue") }
            } header: { Text("Wi-Fi Check") } footer: {
                Text("Joining requires system approval and leaves an app-owned Wi-Fi configuration. Stop retains it; Forget removes only that configuration and does not restore the previous network. This check sends no bike commands or screen content and does not authenticate the dashboard.")
            }
            Section {
                Button {
                    inputFocused = false
                    endpointFocused = false
                    model.startDashboardPattern()
                } label: {
                    Label("Start HELLO 450NK", systemImage: "play.rectangle")
                }
                .disabled(!model.canVerify || !workloadAvailable || !model.joinOnly)
                .accessibilityIdentifier("startDashboardPattern")
            } header: { Text("Test pattern") } footer: {
                Text("Stay on this screen for the 10-second pattern. It uses generated frames only.")
            }
            Section {
                Picker("Session duration", selection: Binding(get: { model.mirrorDuration },
                                                              set: model.selectMirrorDuration)) {
                    ForEach(MirrorDuration.allCases, id: \.self) { duration in
                        Text("\(duration.rawValue) min").tag(duration)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("mirrorDuration")
                .disabled(model.busy || confirmMirror)
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Retry once if disconnected", isOn: Binding(get: { model.autoRecover },
                                                                        set: model.setAutoRecover))
                        .disabled(model.busy || confirmMirror)
                        .accessibilityIdentifier("mirrorRecovery")
                    Text("Sharing stays on for up to 20 seconds during recovery. Video can resume automatically on the same Wi-Fi, dashboard service and address. Use the system sharing indicator to stop.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                // Keep consent inline so the system picker has no dismissing modal to compete with.
                if model.mirrorTest && model.phase == .selectingDisplay {
                    if model.displayWasSelected {
                        if capture.state.phase == .capturing {
                            ProgressView("Waiting for first complete frame")
                        } else {
                            ProgressView("Starting display capture…")
                        }
                    } else {
                        ProgressView("Select the display in iOS screen sharing…")
                    }
                } else if model.phase == .settling {
                    ProgressView("Waiting up to 5 seconds for Wi-Fi…")
                } else if model.busy && model.report?.state == "Reconnecting" && model.mirrorTest {
                    ProgressView("Reconnecting to dashboard…")
                } else if model.mirrorTest && model.busy {
                    if model.phase == .mirroring {
                        if (model.patternSnapshot?.sentFrames ?? 0) == 0 {
                            if (model.patternSnapshot?.frames ?? 0) > 0 {
                                ProgressView("Waiting for first video write")
                            } else {
                                ProgressView(model.patternSnapshot?.waitingFor ?? "Waiting for first video write…")
                            }
                        } else {
                            Label("Video writes active", systemImage: "video")
                        }
                    } else {
                        ProgressView(model.phase.rawValue)
                    }
                } else if confirmMirror && canMirror {
                    Text("Share for up to \(model.mirrorDuration.rawValue) min on your own parked bike. Other apps and notifications may be visible. EasyConnect sends video without transport encryption and cannot verify the dashboard’s identity.")
                    Button("Continue to Screen Sharing") {
                        confirmMirror = false
                        guard visible, canMirror else { return }
                        capture.startMirroring(to: model)
                    }
                    Button("Cancel", role: .cancel) { confirmMirror = false }
                } else {
                    Button {
                        inputFocused = false
                        endpointFocused = false
                        confirmMirror = true
                    } label: {
                        Label("Mirror Display to Bike", systemImage: "rectangle.on.rectangle")
                    }
                    .disabled(!canMirror)
                    .accessibilityIdentifier("mirrorDisplay")
                }
                if model.mirrorTest && model.canStop {
                    Button("Stop", role: .destructive) { model.stop() }
                }
                if model.mirrorTest {
                    LabeledContent("Capture", value: capture.state.phase.rawValue.capitalized)
                    if let issue = capture.issue { Text(issue).foregroundStyle(.red) }
                }
            } header: { Text("Live display · Session duration") } footer: {
                Text("Leave the address blank. Timing starts with the first video frame. Wait for the bike to show your screen before opening Waze. Keep the phone unlocked. Stop here or use the sharing indicator. No audio or recording.")
            }
            Section {
                if model.canStop && !model.mirrorTest {
                    Button("Stop", role: .destructive) { model.stop() }
                }
                if let snapshot = model.patternSnapshot {
                    LabeledContent("Session", value: snapshot.phase.rawValue)
                    if !model.mirrorTest && snapshot.active && snapshot.frames == 0 {
                        ProgressView(snapshot.waitingFor)
                    }
                    if let wake = snapshot.wakeAcceptedMS {
                        LabeledContent("Time to wake reply", value: "\(wake) ms")
                    }
                    if let first = snapshot.firstFrameMS {
                        LabeledContent("Time to first frame", value: "\(first) ms")
                        if model.mirrorTest, let last = snapshot.lastFrameMS {
                            let seconds = (last - first) / 1000
                            LabeledContent("Video span", value: String(format: "%02d:%02d", seconds / 60, seconds % 60))
                        }
                    }
                    if let failure = snapshot.failure, let stage = snapshot.failedDuring {
                        Text("\(stage.rawValue) · \(failure.rawValue)")
                            .foregroundStyle(.red).accessibilityIdentifier("dashboardFailure")
                        if let detail = snapshot.detail { Text(detail).font(.callout) }
                        if failure == .deadline && model.mirrorTest {
                            Text("Check MotoPlay and Wi-Fi, then start sharing again.")
                        }
                        if snapshot.wakeAccepted && !snapshot.missingSteps.isEmpty {
                            Text("Missing steps — " + snapshot.missingSteps.joined(separator: ", "))
                                .font(.footnote)
                        }
                    }
                    if !snapshot.wakeAccepted {
                        LabeledContent("Listeners ready", value: "\(snapshot.listenersReady) / 3")
                        LabeledContent("Wake progress", value: snapshot.wakeProgress)
                        LabeledContent("Wake reply bytes", value: String(snapshot.wakeReplyBytes))
                    }
                    LabeledContent("Wake accepted", value: snapshot.wakeAccepted ? "Yes" : "No")
                    LabeledContent("Media starts", value: String(snapshot.mediaStarts))
                    LabeledContent(model.mirrorTest ? "Handshake" : "Pattern handshake", value: "\(snapshot.handshakeSteps) / \(snapshot.handshakeTotal)")
                    if let start = snapshot.startChannel { LabeledContent("Start on", value: start) }
                    if let pull = snapshot.pullChannel { LabeledContent("Pull on", value: pull) }
                    LabeledContent("Last command", value: snapshot.lastCommand)
                    if snapshot.phase == .failed && !snapshot.recentPXC.isEmpty {
                        Text("PXC commands seen · " + snapshot.recentPXC.joined(separator: ", "))
                            .font(.footnote.monospaced()).textSelection(.enabled)
                    }
                    if let request = snapshot.captureRequest {
                        LabeledContent("Requested video", value: "\(request.width) × \(request.height) @ \(request.fps)")
                        LabeledContent("Requested encoder", value: request.encoder.map(String.init) ?? "Default")
                        LabeledContent("Codec support", value: request.codecSupport.map(String.init) ?? "Omitted")
                        LabeledContent("Media 16 bytes", value: String(request.byteCount))
                    }
                    LabeledContent("Video", value: snapshot.format)
                    LabeledContent(model.mirrorTest ? "Display frames" : "Pattern frames", value: String(snapshot.frames))
                    LabeledContent("Keyframes", value: String(snapshot.keyframes))
                }
            } header: { Text("Dashboard test") } footer: {
                Text("Both tests use a temporary identity and the discovered dashboard service. A clock sync request can use phone time if the dashboard clock is unset.")
            }
            if let report = diagnosticsReport {
                MirrorDiagnosticsView(report: report, canShare: canExportDiagnostics, preview: {
                    guard canExportDiagnostics, let json = diagnosticsReport?.json else { return }
                    diagnosticsPreview = DiagnosticsPreview(json: json)
                }, clear: {
                    guard canExportDiagnostics else { return }
                    diagnosticsPreview = nil
                    #if DEBUG && targetEnvironment(simulator)
                    if useDiagnosticsFixture { fixtureCleared = true; return }
                    #endif
                    model.clearDiagnostics()
                })
            }
        }
        .navigationTitle("Pairing & Wi-Fi").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button { inputFocused = false; endpointFocused = false } label: { Image(systemName: "keyboard.chevron.compact.down") }
                    .accessibilityLabel("Dismiss Keyboard").accessibilityIdentifier("dismissPairingKeyboard")
                    .help("Dismiss Keyboard")
            }
        }
        .sheet(isPresented: $scanning) {
            NavigationStack {
                PairingScanner(received: { payload in
                    guard model.canImport else { scanning = false; return }
                    model.importPairing(payload); scanning = false
                }, failed: {
                    cameraIssue = "QR scanning could not continue"; scanning = false
                })
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Scan Pairing QR").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { scanning = false } }
                }
            }
        }
        .sheet(item: $diagnosticsPreview) { preview in
            NavigationStack {
                Group {
                    if canExportDiagnostics && diagnosticsReport?.json == preview.json {
                        ScrollView {
                            Text(verbatim: preview.json)
                                .font(.system(.footnote, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityIdentifier("mirrorDiagnosticsJSON")
                        }
                        .safeAreaInset(edge: .bottom) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("This summary contains session metrics and status, without screen content or pairing credentials. Review it before sharing.")
                                    .font(.footnote).foregroundStyle(.secondary)
                                ShareLink(item: preview.json) { Label("Share JSON", systemImage: "square.and.arrow.up") }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding().background(.regularMaterial)
                        }
                    } else {
                        Text("Diagnostics unavailable")
                    }
                }
                .padding()
                .navigationTitle("Export Diagnostics")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { diagnosticsPreview = nil }
                    }
                }
            }
        }
        .onChange(of: canExportDiagnostics) { _, allowed in
            if !allowed { diagnosticsPreview = nil }
        }
        .onAppear { visible = true }
        .onDisappear { visible = false; confirmMirror = false; input = ""; scanning = false; model.stop() }
        .onChange(of: canMirror) { _, allowed in
            if !allowed { confirmMirror = false }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { input = ""; scanning = false }
        }
    }

    private func requestScanner() {
        cameraIssue = nil
        guard DataScannerViewController.isSupported else { cameraIssue = "QR scanning unavailable on this device"; return }
        requestingCamera = true
        Task { @MainActor in
            let authorized = await AVCaptureDevice.requestAccess(for: .video)
            requestingCamera = false
            guard visible, scenePhase == .active else { return }
            guard authorized else { cameraIssue = "Camera access denied; check Settings"; return }
            guard model.canImport, DataScannerViewController.isAvailable else {
                cameraIssue = "QR scanning unavailable right now"; return
            }
            inputFocused = false; endpointFocused = false; scanning = true
        }
    }
}

private struct PairingScanner: UIViewControllerRepresentable {
    let received: (String) -> Void
    let failed: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(received: received, failed: failed) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
                                               qualityLevel: .balanced, recognizesMultipleItems: false,
                                               isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        do { try scanner.startScanning() } catch {
            let coordinator = context.coordinator
            Task { @MainActor in coordinator.fail() }
        }
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning(); scanner.delegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let received: (String) -> Void
        let failed: () -> Void
        var completed = false
        init(received: @escaping (String) -> Void, failed: @escaping () -> Void) {
            self.received = received; self.failed = failed
        }
        func fail() { guard !completed else { return }; completed = true; failed() }
        func dataScanner(_ scanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            scanner.stopScanning(); fail()
        }
        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !completed else { return }
            for item in addedItems {
                if case .barcode(let barcode) = item, let payload = barcode.payloadStringValue {
                    completed = true; scanner.stopScanning(); received(payload); return
                }
            }
        }
    }
}

private struct DiagnosticsPreview: Identifiable {
    let id = UUID()
    let json: String
}

private struct MirrorDiagnosticsView: View {
    let report: MirrorReport
    let canShare: Bool
    let preview: () -> Void
    let clear: () -> Void

    var body: some View {
        Section {
            LabeledContent("State", value: report.state)
            if let reason = report.reason { LabeledContent("Reason", value: reason) }
            LabeledContent("Capture time", value: String(format: "%.1f s", report.durationSeconds))
            LabeledContent("Capture / encoded FPS", value: String(format: "%.1f / %.1f", report.captureFPS, report.encodedFPS))
            LabeledContent("Video bitrate", value: String(format: "%.2f Mbps", report.videoKbps / 1000))
            LabeledContent("Encoded / sent", value: "\(report.encodedFrames) / \(report.sentFrames)")
            if let ms = report.consentToDisplayMS { LabeledContent("Consent to complete display", value: "\(ms) ms") }
            if let ms = report.consentToTransportMS { LabeledContent("Consent to transport start", value: "\(ms) ms") }
            if let ms = report.consentToVideoWriteMS { LabeledContent("Consent to first video write", value: "\(ms) ms") }
            LabeledContent("Replaced before encoding", value: String(report.replacedFrames))
            LabeledContent("Pending writes / peak", value: "\(report.queueDepth) / \(report.peakQueueDepth)")
            LabeledContent("Encoder resets", value: String(report.encoderResets))
            LabeledContent("Thermal / peak", value: "\(report.thermal) / \(report.peakThermal)")
            LabeledContent("Reconnects / attempts", value: "\(report.reconnects) / \(report.reconnectAttempts)")
            if let loss = report.lastInterruption { LabeledContent("Last interruption", value: loss) }
            if canShare {
                if report.json != nil {
                    Button(action: preview) {
                        Label("Export Diagnostics", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("exportMirrorDiagnostics")
                } else {
                    Text("Diagnostics unavailable").foregroundStyle(.secondary)
                }
                Button("Clear Diagnostics", role: .destructive, action: clear)
                    .accessibilityIdentifier("clearMirrorDiagnostics")
            }
        } header: { Text("Mirroring diagnostics") } footer: {
            Text("Rates average over capture time. Sent counts completed phone writes. Replacement happens when a newer capture arrives before a dashboard pull. Export after sharing stops to review or share the JSON summary.")
        }
    }
}
