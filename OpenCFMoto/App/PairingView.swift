import AVFoundation
import Combine
import SwiftUI
import VisionKit
#if NAV13
import OpenCFMotoCore
import CapturedVideo
import EasyConnectTransport
#endif

struct PairingView: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var model: WiFiConnectionModel
    @ObservedObject var capture: ScreenCaptureProbe
    let workloadAvailable: Bool
    @ObservedObject var pattern: EasyConnectPatternModel
    #if NAV13
    var close: (() -> Void)? = nil
    #endif
    @State private var pairing = false
    @State private var settings = false
    @State private var showDetails = false
    @State private var confirmMirror = false
    @State private var wifiVerified = false
    @State private var mirrorCaptureRequested = false
    @StateObject private var scanner = PairingScanController()

    #if NAV13
    private var canReturnHome: Bool {
        scenePhase == .active && !model.busy &&
            !pattern.running && !capture.preventsModeExit &&
            !pairing && !settings && !showDetails && !confirmMirror &&
            !scanner.scanning && !scanner.requesting && !scanner.pendingWork
    }
    #endif

    private var canMirror: Bool {
        scenePhase == .active && capture.canStart && model.canVerify && workloadAvailable && model.joinOnly
    }
    private var sharing: Bool { model.mirrorTest && model.busy }
    private var status: String {
        if model.busy { return model.phase.rawValue }
        if !model.hasPairing { return "Pairing required" }
        if model.phase == .failed { return "Failed" }
        if model.phase == .stopped { return "Stopped" }
        if model.phase == .completed { return "Completed" }
        if wifiVerified { return "Wi-Fi verified" }
        if model.phase == .idle || model.phase == .associated || model.phase == .reachable { return "Ready to join" }
        return model.phase.rawValue
    }
    private var hint: String {
        if !model.hasPairing { return "Scan the QR code on your dashboard to pair." }
        if model.phase == .failed { return "Check your bike’s Wi-Fi and dashboard before trying again." }
        if model.phase == .stopped { return "Sharing has stopped. You can start again when ready." }
        if model.phase == .completed { return "The session is complete. You can start again when ready." }
        if !model.joinOnly { return "Clear the manual endpoint in Advanced Pairing to mirror your display." }
        if wifiVerified { return "Tap Mirror Display to Bike when you are ready." }
        if model.phase == .associated || model.phase == .reachable { return "Check your bike’s Wi-Fi before sharing." }
        return "Join your bike’s Wi-Fi to prepare for display sharing."
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                hero
                if model.canStop && !sharing {
                    Button("Stop", role: .destructive) { model.stop() }
                        .buttonStyle(.borderedProminent).tint(.red)
                }
                if sharing {
                    activeSession
                } else {
                    setup
                    if model.hasPairing { mirrorControls }
                    advancedPairingButton
                }
                if model.phase == .failed {
                    Text(model.issue?.rawValue ?? "The connection could not be completed. Check Wi-Fi and your dashboard, then try again.")
                        .font(.callout).foregroundStyle(.orange)
                    Button("View Connection Details") {
                        confirmMirror = false
                        mirrorCaptureRequested = false
                        showDetails = true
                        settings = true
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.busy || !workloadAvailable)
                } else if let issue = model.issue {
                    Text(issue.rawValue).font(.callout).foregroundStyle(.red)
                }
                if let issue = capture.issue, mirrorCaptureRequested, model.mirrorTest, !sharing {
                    Text(issue).font(.footnote).foregroundStyle(.red)
                }
            }
            .frame(maxWidth: 680)
            .padding(.horizontal, 20).padding(.vertical, 16)
            .frame(maxWidth: .infinity)
        }
        .background(DashboardInk.base.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbarBackground(DashboardInk.base, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .navigationTitle("OpenCFMoto")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            #if NAV13
            if let close {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        guard canReturnHome else { return }
                        close()
                    } label: {
                        Label("Home", systemImage: "house")
                    }
                    .disabled(!canReturnHome)
                    .accessibilityIdentifier("mirrorReturnHome")
                }
            }
            #endif
            ToolbarItem(placement: .topBarTrailing) {
                if model.canStop {
                    Button("Stop", role: .destructive) { model.stop() }.tint(.red)
                } else {
                    Button {
                        confirmMirror = false
                        mirrorCaptureRequested = false
                        showDetails = false
                        settings = true
                    } label: { Label("Settings", systemImage: "gearshape") }
                        .accessibilityIdentifier("openSettings")
                        .disabled(model.busy || !workloadAvailable)
                }
            }
        }
        .sheet(isPresented: $pairing) {
            NavigationStack {
                PairingSettingsView(model: model, workloadAvailable: workloadAvailable)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { pairing = false }.disabled(model.busy)
                                .accessibilityIdentifier("closePairing")
                        }
                    }
            }
            .environment(\.colorScheme, .dark)
            .interactiveDismissDisabled(model.busy)
        }
        .sheet(isPresented: $settings, onDismiss: { showDetails = false }) {
            NavigationStack {
                RiderSettingsView(model: model, capture: capture, pattern: pattern, workloadAvailable: workloadAvailable)
                    .navigationDestination(isPresented: $showDetails) {
                        ConnectionDetailsView(model: model)
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { settings = false }
                                .disabled(model.busy || pattern.running || !capture.resourcesSettled)
                                .accessibilityIdentifier("closeWorkspace")
                        }
                    }
            }
            .environment(\.colorScheme, .dark)
            .interactiveDismissDisabled(model.busy || pattern.running || !capture.resourcesSettled)
        }
        .onChange(of: canMirror) { _, allowed in if !allowed { confirmMirror = false } }
        .onChange(of: model.phase) { _, phase in
            if phase == .associated || phase == .reachable {
                wifiVerified = scenePhase == .active
            } else if phase != .mirroring && phase != .recovering {
                wifiVerified = false
            }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .background { wifiVerified = false } }
        .task(id: wifiVerified) {
            guard wifiVerified else { return }
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            guard !Task.isCancelled else { return }
            wifiVerified = false
        }
        .pairingScanner(scanner)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("My bike").font(.largeTitle.weight(.bold)).tracking(-1)
                Spacer(minLength: 8)
                if !sharing {
                    Label(status, systemImage: !model.hasPairing ? "wifi.slash" : (wifiVerified ? "checkmark.circle.fill" : "wifi"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(model.phase == .failed ? Color.orange : (wifiVerified ? DashboardInk.accent : Color.secondary))
                        .accessibilityIdentifier("homeWiFiStatus")
                }
            }
            MotorcycleDrawing().frame(height: 140).accessibilityHidden(true)
            if !sharing {
                Text(hint).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            }
        }
        .dashboardPanel()
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !model.hasPairing {
                Button { scanner.request(model: model) } label: {
                    Label("Scan QR", systemImage: "qrcode.viewfinder")
                }
                .buttonStyle(DashboardActionStyle())
                .disabled(!model.canImport || !workloadAvailable || scanner.requesting || scenePhase != .active)
                .accessibilityIdentifier("scanQR")
            }
            if let issue = scanner.issue {
                Text(issue).font(.callout).foregroundStyle(.red)
                Text("Use Advanced Pairing to enter the pairing URL.").font(.footnote).foregroundStyle(.secondary)
            }
            if model.hasPairing, !model.busy, capture.resourcesSettled, let ssid = model.pairedSSID {
                HStack {
                    LabeledContent("Network", value: ssid).accessibilityIdentifier("homePairingNetwork")
                    if wifiVerified || model.phase == .associated || model.phase == .reachable {
                        Button("Check again") {
                            guard model.canVerify, workloadAvailable else { return }
                            wifiVerified = false
                            model.verifyCurrentWiFi()
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                        .disabled(!model.canVerify || !workloadAvailable)
                    }
                }
            }
            if model.hasPairing && !model.busy && !wifiVerified && !confirmMirror {
                Button {
                    guard workloadAvailable, model.canConnect else { return }
                    model.connect()
                } label: {
                    Label(model.joinOnly ? "Join Wi-Fi" : "Join & Check", systemImage: "wifi")
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .dashboardPriority(true).disabled(!model.canConnect || !workloadAvailable)
                .accessibilityIdentifier("homeJoinWiFi")
            }
        }
    }

    private var advancedPairingButton: some View {
            Button {
            scanner.cancel()
            confirmMirror = false
            pairing = true
        } label: {
            Label("Advanced Pairing", systemImage: "slider.horizontal.3")
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.bordered).disabled(model.busy || scanner.requesting)
        .accessibilityIdentifier("openPairing")
    }

    private var mirrorControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Live display").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if confirmMirror && canMirror {
                Text(mirrorConsent).font(.callout)
                Button("Continue to Screen Sharing") {
                    confirmMirror = false
                    guard canMirror else { return }
                    mirrorCaptureRequested = true
                    capture.startMirroring(to: model)
                }
                .buttonStyle(DashboardActionStyle())
                Button("Cancel", role: .cancel) { confirmMirror = false }
            } else {
                Button { confirmMirror = true } label: {
                    Label("Mirror Display to Bike", systemImage: "rectangle.on.rectangle")
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                }
                .dashboardPriority(wifiVerified)
                .disabled(!canMirror)
                .accessibilityIdentifier("mirrorDisplay")
            }
            Text("Keep your phone unlocked. Open navigation once video appears on the dashboard.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .dashboardPanel()
    }

    private var mirrorConsent: String {
        let limit = model.mirrorDuration == .manual ? "until you stop sharing" : "for up to \(model.mirrorDuration.rawValue) min from the first video frame"
        let retry = model.autoRecover ? " Sharing may resume once after a disconnect within 20 seconds." : ""
        return "Share on your own parked bike \(limit). Other apps and notifications may be visible. EasyConnect sends video without transport encryption and cannot verify the dashboard’s identity.\(retry)"
    }

    private var activeSession: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Display sharing", systemImage: "video.fill")
                .font(.title3.weight(.semibold)).foregroundStyle(DashboardInk.accent)
            if model.phase == .selectingDisplay {
                ProgressView(model.displayWasSelected ? "Waiting for display capture…" : "Select the display in iOS screen sharing…")
            } else if model.report?.state == "Reconnecting" || model.phase == .recovering {
                ProgressView("Reconnecting to your bike…")
            } else if (model.patternSnapshot?.sentFrames ?? 0) > 0 {
                Text("Video is being sent to your dashboard.")
            } else {
                ProgressView("Connecting to your bike…")
            }
            Button("Stop Sharing", role: .destructive) { model.stop() }
                .buttonStyle(.borderedProminent).tint(.red)
                .disabled(!model.canStop)
            if let issue = capture.issue { Text(issue).font(.footnote).foregroundStyle(.red) }
            Text("Keep your phone unlocked. You can also stop with the system sharing indicator.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .dashboardPanel()
    }
}

private struct RiderSettingsView: View {
    @ObservedObject var model: WiFiConnectionModel
    @ObservedObject var capture: ScreenCaptureProbe
    @ObservedObject var pattern: EasyConnectPatternModel
    let workloadAvailable: Bool

    private var available: Bool { !model.busy && !pattern.running && capture.resourcesSettled && workloadAvailable }

    var body: some View {
        Form {
            Section {
                Button {
                    guard available else { return }
                    model.setAutoRecover(!model.autoRecover)
                } label: {
                    HStack {
                        Text("Retry once if disconnected")
                        Spacer()
                        Image(systemName: model.autoRecover ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(model.autoRecover ? DashboardInk.accent : Color.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityValue(model.autoRecover ? "On" : "Off")
                .accessibilityIdentifier("mirrorRecovery")
                .disabled(!available)
            } footer: {
                Text("Sharing stays on for up to 20 seconds during recovery. Video can resume automatically on the same Wi-Fi, dashboard service and address. Use the system sharing indicator to stop.")
            }
            Section("Tools") {
                NavigationLink { DiagnosticsSheet(model: model, capture: capture) } label: {
                    Label("Mirroring diagnostics", systemImage: "chart.bar.xaxis")
                }
                .accessibilityIdentifier("openDiagnostics")
                NavigationLink {
                    DeveloperToolsView(capture: capture, pattern: pattern, wifi: model)
                        .navigationBarBackButtonHidden(pattern.running || !capture.resourcesSettled || model.busy)
                } label: {
                    Label("Developer Tools", systemImage: "wrench.and.screwdriver")
                }
                .accessibilityIdentifier("openDeveloperTools")
                NavigationLink { ConnectionDetailsView(model: model) } label: {
                    Label("Connection Details", systemImage: "list.bullet.rectangle")
                }
                .accessibilityIdentifier("openConnectionDetails")
            }
            .disabled(!available)
        }
        .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
    }
}

private enum DashboardInk {
    static let base = Color(red: 0.035, green: 0.065, blue: 0.095)
    static let panel = Color(red: 0.065, green: 0.105, blue: 0.14)
    static let accent = Color(red: 0.25, green: 0.91, blue: 0.81)
}

private extension View {
    @ViewBuilder
    func dashboardPriority(_ primary: Bool) -> some View {
        if primary {
            self.buttonStyle(DashboardActionStyle())
        } else {
            self.buttonStyle(.bordered)
        }
    }

    func dashboardPanel() -> some View {
        padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DashboardInk.panel, in: RoundedRectangle(cornerRadius: 20))
            .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.09), lineWidth: 1).allowsHitTesting(false) }
    }
}

private struct DashboardActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ActionLabel(configuration: configuration)
    }
    private struct ActionLabel: View {
        @Environment(\.isEnabled) private var enabled
        let configuration: Configuration
        var body: some View {
            configuration.label
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 13).padding(.horizontal, 12)
                .foregroundStyle(enabled ? DashboardInk.base : Color.secondary)
                .background(enabled ? DashboardInk.accent.opacity(configuration.isPressed ? 0.7 : 1) : Color.white.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

// Original side-profile illustration, drawn in a fixed design coordinate space.
private struct MotorcycleDrawing: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 360, size.height / 160)
            var drawing = context
            drawing.translateBy(x: (size.width - 360 * scale) / 2, y: (size.height - 160 * scale) / 2)
            drawing.scaleBy(x: scale, y: scale)
            func line(_ points: [CGPoint], _ color: Color, width: CGFloat = 1.5, closed: Bool = false) {
                guard let first = points.first else { return }
                var path = Path()
                path.move(to: first)
                for point in points.dropFirst() { path.addLine(to: point) }
                if closed { path.closeSubpath() }
                drawing.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            func pts(_ values: [(CGFloat, CGFloat)]) -> [CGPoint] { values.map { CGPoint(x: $0.0, y: $0.1) } }
            func ring(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color, _ width: CGFloat) {
                let path = Path(ellipseIn: CGRect(x: x-r, y: y-r, width: r*2, height: r*2))
                drawing.stroke(path, with: .color(color), lineWidth: width)
            }
            let grid = Color.white.opacity(0.08)
            for x in stride(from: 0, through: 360, by: 20) {
                line(pts([(CGFloat(x), 0), (CGFloat(x), 160)]), grid, width: 0.6)
            }
            for y in stride(from: 0, through: 160, by: 20) {
                line(pts([(0, CGFloat(y)), (360, CGFloat(y))]), grid, width: 0.6)
            }
            let ink = DashboardInk.accent
            let soft = Color(red: 0.42, green: 0.72, blue: 0.74)
            line(pts([(15, 144), (345, 144)]), soft.opacity(0.5), width: 1)
            for x: CGFloat in [76, 284] {
                ring(x, 111, 30, ink, 2.5)
                ring(x, 111, 25, soft, 1)
                ring(x, 111, 16, soft.opacity(0.8), 1)
                for spoke in 0..<10 {
                    let a = Double(spoke) * .pi / 5
                    line(pts([(x + cos(a)*5, 111 + sin(a)*5), (x + cos(a)*24, 111 + sin(a)*24)]), soft, width: 0.9)
                }
                ring(x, 111, 4, ink, 2)
            }
            line(pts([(76,111),(133,95),(153,104),(80,115)]), ink, closed: true)
            line(pts([(113,70),(145,102),(186,106),(225,64),(164,78),(145,102)]), ink, width: 2)
            line(pts([(145,102),(161,119),(194,118),(215,91),(225,64)]), soft, width: 2)
            line(pts([(225,59),(237,57),(286,111),(278,114),(231,69)]), ink, width: 2, closed: true)
            line(pts([(217,53),(228,44),(237,45),(243,51)]), ink, width: 2)
            line(pts([(232,47),(240,42),(246,44)]), soft, width: 1.5)
            line(pts([(236,54),(250,56),(254,66),(240,69),(235,63)]), ink, closed: true)
            line(pts([(30,55),(74,58),(105,68),(129,69),(146,58),(172,48),(198,48),(218,57),(222,64),(199,77),(169,81),(145,75),(119,74),(98,70),(69,64),(43,64)]), ink, width: 2.3, closed: true)
            line(pts([(73,59),(92,57),(118,60),(132,66)]), soft, width: 2)
            line(pts([(147,58),(172,54),(194,54),(209,60)]), soft)
            line(pts([(163,83),(190,80),(204,90),(193,107),(164,109),(155,96)]), ink, width: 1.7, closed: true)
            for y: CGFloat in [88, 93, 98] {
                line(pts([(164,y),(193,y-3)]), soft)
            }
            line(pts([(159,111),(146,123),(110,123),(96,117)]), soft, width: 2)
            line(pts([(252,86),(266,79),(285,79),(296,85)]), ink, width: 1.5)
            ring(180, 104, 6, soft, 1)
        }
    }
}

private struct PairingSettingsView: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var model: WiFiConnectionModel
    let workloadAvailable: Bool
    @StateObject private var scanner = PairingScanController()
    @State private var input = ""
    @FocusState private var inputFocused: Bool
    @FocusState private var endpointFocused: Bool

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
                    Button { scanner.request(model: model) } label: { Image(systemName: "qrcode.viewfinder") }
                        .disabled(!model.canImport || scanner.requesting)
                        .accessibilityLabel("Scan Pairing QR").accessibilityIdentifier("scanPairing")
                        .help("Scan Pairing QR")
                    Button { model.clearPairing(); input = "" } label: { Image(systemName: "trash") }
                        .disabled((!model.hasPairing && model.authenticationHint == nil) || !model.canImport)
                        .accessibilityLabel("Clear Pairing").accessibilityIdentifier("clearPairing")
                        .help("Clear Pairing")
                }.buttonStyle(.borderless)
                    if let ssid = model.pairedSSID, !model.busy, workloadAvailable {
                    LabeledContent { Text(ssid).accessibilityIdentifier("pairingNetworkValue") } label: { Text("Network") }
                    LabeledContent("Mode", value: "Ordinary AP")
                    LabeledContent("Security", value: "WPA personal")
                }
                if let hint = model.authenticationHint {
                    LabeledContent("QR authentication", value: hint)
                        .accessibilityIdentifier("pairingAuthenticationHint")
                }
                if let issue = scanner.issue { Text(issue).foregroundStyle(.red) }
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
        }
        .navigationTitle("Advanced Pairing").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button { inputFocused = false; endpointFocused = false } label: { Image(systemName: "keyboard.chevron.compact.down") }
                    .accessibilityLabel("Dismiss Keyboard").accessibilityIdentifier("dismissPairingKeyboard")
                    .help("Dismiss Keyboard")
            }
        }
        .pairingScanner(scanner)
        .onDisappear { input = "" }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { input = "" }
        }
    }
}

private struct ConnectionDetailsView: View {
    @ObservedObject var model: WiFiConnectionModel
    var body: some View {
        Form {
            Section {
                if model.canStop && !model.mirrorTest {
                    Button("Stop", role: .destructive) { model.stop() }
                }
                if let issue = model.issue {
                    Text(issue.rawValue).foregroundStyle(.red)
                } else if let reason = model.report?.reason {
                    Text(reason).foregroundStyle(.secondary)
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
                } else {
                    Text("No dashboard session details are available yet.")
                        .foregroundStyle(.secondary)
                }
            } header: { Text("Dashboard test") } footer: {
                Text("Both tests use a temporary identity and the discovered dashboard service. A clock sync request can use phone time if the dashboard clock is unset.")
            }
        }
        .navigationTitle("Connection Details").navigationBarTitleDisplayMode(.inline)
    }
}

private struct DiagnosticsSheet: View {
    @ObservedObject var model: WiFiConnectionModel
    @ObservedObject var capture: ScreenCaptureProbe
    @State private var preview: DiagnosticsPreview?
    #if DEBUG && targetEnvironment(simulator)
    @State private var fixtureCleared = false
    #endif
    private var report: MirrorReport? {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-diagnosticsPreviewFixture") {
            guard !fixtureCleared else { return nil }
            var report = MirrorReport()
            report.state = "Stopped"
            return report
        }
        #endif
        return model.report
    }
    private var canExport: Bool { !model.busy && capture.resourcesSettled }

    var body: some View {
        Form {
            Section {
                Picker("Session duration", selection: Binding(get: { model.mirrorDuration }, set: model.selectMirrorDuration)) {
                    Text("Until stopped").tag(MirrorDuration.manual)
                    ForEach([MirrorDuration.one, .five, .fifteen, .thirty], id: \.self) { duration in
                        Text("\(duration.rawValue) min").tag(duration)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("mirrorDuration")
                .disabled(!canExport)
            } header: {
                Text("Session duration")
            }
            if let report {
                MirrorDiagnosticsView(report: report, canShare: canExport, preview: {
                    guard canExport, let json = self.report?.json else { return }
                    preview = DiagnosticsPreview(json: json)
                }, clear: {
                    guard canExport else { return }
                    preview = nil
                    #if DEBUG && targetEnvironment(simulator)
                    if ProcessInfo.processInfo.arguments.contains("-diagnosticsPreviewFixture") {
                        fixtureCleared = true
                        return
                    }
                    #endif
                    model.clearDiagnostics()
                })
            } else {
                Text("No mirroring diagnostics yet.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Mirroring diagnostics").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $preview) { item in
            NavigationStack {
                Group {
                    if canExport && report?.json == item.json {
                        ScrollView {
                            Text(verbatim: item.json)
                                .font(.system(.footnote, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityIdentifier("mirrorDiagnosticsJSON")
                        }
                        .safeAreaInset(edge: .bottom) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("This summary contains session metrics and status, without screen content or pairing credentials. Review it before sharing.")
                                    .font(.footnote).foregroundStyle(.secondary)
                                ShareLink(item: item.json) { Label("Share JSON", systemImage: "square.and.arrow.up") }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding().background(.regularMaterial)
                        }
                    } else {
                        Text("Diagnostics unavailable")
                    }
                }
                .padding()
                .navigationTitle("Export Diagnostics").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { preview = nil }
                            .accessibilityIdentifier("closeDiagnosticsPreview")
                    }
                }
            }
        }
        .onChange(of: canExport) { _, allowed in if !allowed { preview = nil } }
    }
}

// Shared permission and presentation flow for the home and advanced pairing screens.
@MainActor
private final class PairingScanController: ObservableObject {
    @Published var scanning = false
    @Published private(set) var requesting = false
    @Published var issue: String?
    private var visible = false
    private var active = false
    private var pendingPresentation = false
    var pendingWork: Bool { requesting || scanning || pendingPresentation }
    private var generation = 0
    private weak var model: WiFiConnectionModel?

    func appear(active: Bool) {
        visible = true
        setActive(active)
    }

    func disappear() {
        visible = false
        cancel()
    }

    func setActive(_ active: Bool) {
        self.active = active
        if active { presentIfReady() }
    }

    func cancel() {
        generation += 1
        requesting = false
        pendingPresentation = false
        scanning = false
        issue = nil
        model = nil
    }

    func request(model: WiFiConnectionModel) {
        guard visible, active, model.canImport, !requesting else { return }
        issue = nil
        guard DataScannerViewController.isSupported else {
            issue = "QR scanning unavailable on this device"
            return
        }
        self.model = model
        requesting = true
        let request = generation
        Task { @MainActor in
            let authorized = await AVCaptureDevice.requestAccess(for: .video)
            guard generation == request, visible else { return }
            requesting = false
            guard authorized else {
                issue = "Camera access denied; check Settings"
                return
            }
            pendingPresentation = true
            presentIfReady()
        }
    }

    private func presentIfReady() {
        guard visible, active, pendingPresentation else { return }
        pendingPresentation = false
        guard model?.canImport == true, DataScannerViewController.isAvailable else {
            issue = "QR scanning unavailable right now"
            return
        }
        scanning = true
    }

    func receive(_ payload: String) {
        guard scanning, active, model?.canImport == true else { scanning = false; return }
        model?.importPairing(payload)
        scanning = false
    }
}

private struct PairingScannerPresentation: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var scanner: PairingScanController
    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $scanner.scanning) {
                NavigationStack {
                    PairingScanner(received: { scanner.receive($0) }, failed: {
                        scanner.issue = "QR scanning could not continue"
                        scanner.scanning = false
                    })
                    .ignoresSafeArea(edges: .bottom)
                    .navigationTitle("Scan Pairing QR").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { scanner.scanning = false }
                        }
                    }
                }
            }
            .onAppear { scanner.appear(active: scenePhase == .active) }
            .onDisappear { scanner.disappear() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { scanner.cancel() }
                scanner.setActive(phase == .active)
            }
    }
}

private extension View {
    func pairingScanner(_ scanner: PairingScanController) -> some View {
        modifier(PairingScannerPresentation(scanner: scanner))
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
