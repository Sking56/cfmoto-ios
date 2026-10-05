import Combine
import SwiftUI

@main
struct OpenCFMotoApp: App {
    @StateObject private var capture = ScreenCaptureProbe()
    @State private var scope = CaptureScope.fullDisplay
    private let refresh = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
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
                        HStack {
                            Button { capture.start(scope) } label: { Label("Start Capture", systemImage: "record.circle") }
                                .disabled(!capture.canStart)
                                .foregroundStyle(capture.canStart ? Color.accentColor : Color.secondary)
                                .accessibilityIdentifier("startCapture")
                            Spacer()
                            Button { capture.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                                .disabled(!capture.canStop)
                                .foregroundStyle(capture.canStop ? Color.red : Color.secondary)
                                .accessibilityIdentifier("stopCapture")
                        }
                        .buttonStyle(.borderless)
                        if !capture.available { Text("Capture unavailable on this device").foregroundStyle(.secondary) }
                        if let issue = capture.issue { Text(issue).foregroundStyle(.red) }
                    } header: {
                        Text("Capture Probe")
                    } footer: {
                        Text("Full-display sharing can include notifications and other apps. No screen content is saved or transmitted by this probe.")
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
                    Section {
                        Text("Research prototype").font(.footnote).foregroundStyle(.secondary)
                        Text("Bike projection is not available.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .navigationTitle("OpenCFMoto iOS")
                .navigationBarTitleDisplayMode(.inline)
                .onReceive(refresh) { _ in capture.refresh() }
            }
        }
    }
}
