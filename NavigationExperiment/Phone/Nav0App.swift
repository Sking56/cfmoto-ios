import SwiftUI

@main
struct Nav0PhoneApp: App {
    var body: some Scene {
        WindowGroup { Nav0Home() }
    }
}

private struct Nav0Home: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var session = Nav0Session()
    @State private var code = ""
    @State private var minutes = 5
    @State private var confirm = false
    @FocusState private var codeFocused: Bool

    private let limits = [5, 35, 40]

    var body: some View {
        NavigationStack {
            Form {
                if !session.busy {
                    Section {
                        TextField("6-character receiver code", text: $code)
                            .font(.system(.body, design: .monospaced))
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .focused($codeFocused)
                            .privacySensitive()
                            .onChange(of: code) { _, value in
                                code = String(value.uppercased().prefix(6))
                            }
                        Picker("Time limit", selection: $minutes) {
                            ForEach(limits, id: \.self) { limit in Text("\(limit) min").tag(limit) }
                        }
                        Button {
                            codeFocused = false
                            confirm = true
                        } label: {
                            Label("Start walking test", systemImage: "figure.walk")
                        }
                        .disabled(!Nav0Session.validCode(code) || scenePhase != .active)
                    } header: {
                        Text("Trusted Mac receiver")
                    } footer: {
                        Text("Enter the code shown by your Mac on the same trusted Wi-Fi. Allow at least 2 minutes locked for the smoke test, or 30 minutes locked for the longer run, plus setup time.")
                    }
                }

                Section("Session") {
                    LabeledContent("Status", value: status)
                    LabeledContent("Elapsed", value: elapsedText)
                        .monospacedDigit()
                    if session.busy {
                        ProgressView(value: min(session.elapsed, Double(minutes * 60)),
                                     total: Double(minutes * 60)) {
                            Text("Time budget")
                        }
                        Button("Stop test", role: .destructive) { session.stop() }
                            .disabled(session.state == .stopping)
                    }
                }

                Section("Local measurements") {
                    LabeledContent("Location updates", value: String(session.locationCount))
                    LabeledContent("Longest update gap", value: String(format: "%.1f s", session.longestGap))
                    LabeledContent("Walking movement", value: session.walkedMeters >= 10 ? "Detected · ~\(session.walkedMeters) m" : "Not yet detected")
                    LabeledContent("Cards rendered", value: String(session.rendered))
                    LabeledContent("Frames sent", value: String(session.sent))
                    LabeledContent("Thermal", value: session.thermal)
                    LabeledContent("Peak thermal", value: session.peakThermal)
                    LabeledContent("Battery change", value: session.batteryDelta.map { String(format: "%+.0f pp", $0) } ?? "Unavailable")
                }

                Section {
                    Text("Only synthetic turn cards go to the receiver. Location is used locally for coarse progress and is discarded when the test ends. No screen capture or recordings are used.")
                    Text("Keep the Mac awake and stay on trusted Wi-Fi. For a locked run, wait for the Mac to prompt you before locking the phone. Stop from the app to end the test.")
                } header: {
                    Text("Experiment notes")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .navigationTitle("NAV-0 Walking Test")
            .alert("Start location and video?", isPresented: $confirm) {
                Button("Cancel", role: .cancel) {}
                Button("Start test") {
                    guard scenePhase == .active else { return }
                    let receiver = code
                    code = ""
                    session.start(code: receiver, minutes: minutes)
                }
            } message: {
                Text("This test uses walking location while the phone is locked and sends synthetic cards to the selected Mac for up to \(minutes) minutes. iOS may ask for location and local network access.")
            }
            .onAppear { updateScene(scenePhase) }
            .onChange(of: scenePhase) { _, phase in updateScene(phase) }
        }
    }

    private var status: String {
        switch session.state {
        case .idle: "Ready"
        case .authorizing: "Waiting for location permission"
        case .running: session.streaming ? "Sending synthetic cards" : "Connecting to receiver"
        case .stopping: "Stopping"
        case .finished: session.result ?? "Finished"
        }
    }

    private var elapsedText: String {
        let seconds = Int(max(0, session.elapsed))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func updateScene(_ phase: ScenePhase) {
        session.sceneChanged(active: phase == .active, background: phase == .background)
    }
}
