import Combine
import SwiftUI
#if NAV13
import OpenCFMotoCore
import CapturedVideo
import CaptureReceiver
import EasyConnectTransport
import OpenCFMotoVideo
#endif

#if !NAV13
@main
struct OpenCFMotoApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var capture = ScreenCaptureProbe()
    @StateObject private var pattern = EasyConnectPatternModel()
    @StateObject private var wifi = WiFiConnectionModel(joining: AppleWiFiJoining(), checking: AppleWiFiEndpointCheck())
    private let refresh = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                PairingView(model: wifi, capture: capture,
                            workloadAvailable: !pattern.running && capture.resourcesSettled, pattern: pattern)
            }
            .onReceive(refresh) { _ in capture.refresh() }
            .onChange(of: scenePhase) { _, phase in
                wifi.setForeground(phase != .background)
                if phase == .background { pattern.stop() }
            }
        }
    }
}

#endif

#if NAV13
/// Embedded mirror workspace. Returning home never stops a running session.
@MainActor
struct MirrorMode: View {
    let close: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var capture = ScreenCaptureProbe()
    @StateObject private var pattern = EasyConnectPatternModel()
    @ObservedObject var wifi: WiFiConnectionModel
    private let refresh = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            PairingView(model: wifi, capture: capture,
                        workloadAvailable: !pattern.running && capture.resourcesSettled,
                        pattern: pattern, close: close)
        }
        .onReceive(refresh) { _ in capture.refresh() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            wifi.setForeground(phase != .background)
            if phase == .background { pattern.stop() }
        }
    }
}
#endif

struct DeveloperToolsView: View {
    @ObservedObject var capture: ScreenCaptureProbe
    @ObservedObject var pattern: EasyConnectPatternModel
    @ObservedObject var wifi: WiFiConnectionModel
    @FocusState private var patternAddressFocused: Bool
    @State private var scope = CaptureScope.fullDisplay
    @State private var transmit = false
    @State private var receiverCode = ""
    private var receiver: ReceiverConfiguration? { try? ReceiverConfiguration(code: receiverCode.trimmingCharacters(in: .whitespacesAndNewlines)) }

    var body: some View {
                Form {
                    Section {
                        LabeledContent("Status", value: capture.state.phase.rawValue.capitalized)
                            .accessibilityIdentifier("captureStatus")
                        Picker("Requested source", selection: $scope) {
                            Text("Full Display").tag(CaptureScope.fullDisplay)
                            Text("Current App").tag(CaptureScope.currentApplication)
                        }
                        .pickerStyle(.segmented)
                        .disabled(!capture.state.canStart)
                        .accessibilityIdentifier("captureScope")
                        Picker("Mode", selection: $transmit) {
                            Text("Metadata").tag(false)
                            Text("LAN Receiver").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .disabled(!capture.canStart && capture.available)
                        .accessibilityIdentifier("captureMode")
                        if transmit {
                            SecureField("Temporary receiver code", text: $receiverCode)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .disabled(!capture.canStart && capture.available)
                                .accessibilityIdentifier("receiverCode")
                            if !receiverCode.isEmpty, receiver == nil { Text("Invalid receiver code").foregroundStyle(.red) }
                        }
                        HStack {
                            Button { capture.start(scope, receiver: transmit ? receiver : nil) } label: { Label("Start Capture", systemImage: "record.circle") }
                                .disabled(!capture.canStart || pattern.running || wifi.busy || (transmit && receiver == nil))
                                .foregroundStyle(capture.canStart ? Color.accentColor : Color.secondary)
                                .accessibilityIdentifier("startCapture")
                            Spacer()
                        }
                        .buttonStyle(.borderless)
                        if !capture.available { Text("Capture unavailable on this device").foregroundStyle(.secondary) }
                        if let issue = capture.issue { Text(issue).foregroundStyle(.red) }
                    } header: {
                        Text("Capture Probe")
                    } footer: {
                        Text(transmit ? "Full-display sharing can include notifications and other apps. Screen content is sent over an encrypted connection to your chosen Mac for a finite test. No recording is saved."
                                      : "Full-display sharing can include notifications and other apps. No screen content is saved or transmitted in metadata mode.")
                    }
                    if transmit {
                        Section("LAN Video") {
                            LabeledContent("Receiver", value: capture.videoSnapshot.status)
                            LabeledContent("Encoded", value: String(capture.videoSnapshot.encoded))
                            LabeledContent("Encoder resets", value: String(capture.videoSnapshot.encoderResets))
                            LabeledContent("Reset operation", value: capture.videoSnapshot.encoderResetOperation?.rawValue ?? "None")
                            LabeledContent("Dropped", value: String(capture.videoSnapshot.dropped))
                            LabeledContent("Queued", value: String(capture.videoSnapshot.queued))
                            LabeledContent("Sent", value: String(capture.videoSnapshot.sent))
                        }
                        Section("Video Layout") {
                            LabeledContent("Layout revision", value: CaptureVideoSnapshot.layoutRevision)
                            LabeledContent("Orientation source", value: capture.videoSnapshot.orientationSource.rawValue)
                            LabeledContent("Orientations seen", value: capture.videoSnapshot.orientationSummary)
                            LabeledContent("Missing orientation", value: String(capture.videoSnapshot.missingOrientation))
                            LabeledContent("Normalized frames", value: String(capture.videoSnapshot.normalized))
                            LabeledContent("Content pixels", value: capture.videoSnapshot.contentWidth == 0 ? "Not observed"
                                : "\(capture.videoSnapshot.contentWidth) x \(capture.videoSnapshot.contentHeight)")
                            LabeledContent("Upright pixels", value: capture.videoSnapshot.uprightWidth == 0 ? "Not observed"
                                : "\(capture.videoSnapshot.uprightWidth) x \(capture.videoSnapshot.uprightHeight)")
                            LabeledContent("Fit scale", value: capture.videoSnapshot.fitScale == 0 ? "Not observed"
                                : capture.videoSnapshot.fitScale.formatted(.number.precision(.fractionLength(2))) + "x")
                        }
                    }
                    Section("Frame Metadata") {
                        LabeledContent {
                            Text(String(capture.snapshot.frames)).accessibilityIdentifier("frameCount")
                        } label: { Text("Complete frames") }
                        LabeledContent("Incomplete", value: String(capture.snapshot.incomplete))
                        LabeledContent("Invalid", value: String(capture.snapshot.invalid))
                        LabeledContent {
                            Text(capture.snapshot.width == 0 ? "Not observed" : "\(capture.snapshot.width) x \(capture.snapshot.height)")
                                .accessibilityIdentifier("captureDimensions")
                        } label: { Text("Dimensions") }
                        LabeledContent {
                            Text(capture.snapshot.pixelFormat == 0 ? "Not observed" : String(format: "%08X", capture.snapshot.pixelFormat))
                                .accessibilityIdentifier("capturePixelFormat")
                        } label: { Text("Pixel format") }
                        LabeledContent("Planes", value: String(capture.snapshot.planes))
                        LabeledContent("Orientation", value: capture.snapshot.orientation.map(String.init) ?? "Not observed")
                    }
                    Section("Dashboard Simulator") {
                        LabeledContent("Session", value: pattern.snapshot.phase.rawValue)
                            .accessibilityIdentifier("patternStatus")
                        TextField("Mac IPv4 address", text: $pattern.host)
                            .focused($patternAddressFocused)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.decimalPad)
                            .disabled(pattern.running).accessibilityIdentifier("patternHost")
                        LabeledContent("Profile", value: "Synthetic identity")
                        LabeledContent("Pattern frames", value: String(pattern.snapshot.frames))
                            .accessibilityIdentifier("patternFrames")
                        LabeledContent("Pattern keyframes", value: String(pattern.snapshot.keyframes))
                        HStack {
                            Button { pattern.start() } label: { Label("Start Pattern", systemImage: "play.rectangle") }
                                .disabled(pattern.configuration == nil || pattern.running || wifi.busy || !capture.resourcesSettled)
                                .accessibilityIdentifier("startPattern")
                            Spacer()
                            Button { pattern.stop() } label: { Image(systemName: "stop.fill") }
                                .disabled(!pattern.canStop).tint(.red)
                                .accessibilityLabel("Stop Pattern").accessibilityIdentifier("stopPattern")
                                .help("Stop Pattern")
                        }
                        .buttonStyle(.borderless)
                        if let issue = pattern.snapshot.failure, issue != .stopped {
                            Text(issue.rawValue).foregroundStyle(.red)
                        }
                    }
                    Section {
                        Button {
                            wifi.startDashboardPattern()
                        } label: {
                            Label("Start HELLO 450NK", systemImage: "play.rectangle")
                        }
                        .disabled(!wifi.canVerify || pattern.running || !capture.resourcesSettled || !wifi.joinOnly)
                        .accessibilityIdentifier("startDashboardPattern")
                        if wifi.busy {
                            Button("Stop Dashboard Test", role: .destructive) { wifi.stop() }
                                .disabled(!wifi.canStop)
                        }
                    } header: {
                        Text("Dashboard test")
                    } footer: {
                        Text("Stay on this screen for the 10-second pattern. It uses generated frames only.")
                    }
                }
                .navigationTitle("Developer Tools")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        if patternAddressFocused {
                            Spacer()
                            Button { patternAddressFocused = false } label: { Image(systemName: "keyboard.chevron.compact.down") }
                                .accessibilityLabel("Dismiss Keyboard").accessibilityIdentifier("dismissPatternKeyboard")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { capture.stop() } label: { Image(systemName: "stop.fill") }
                            .disabled(!capture.canStop).tint(.red)
                            .accessibilityLabel("Stop Capture").accessibilityIdentifier("stopCapture")
                    }
                }
                .onDisappear { receiverCode = ""; patternAddressFocused = false }
    }
}
