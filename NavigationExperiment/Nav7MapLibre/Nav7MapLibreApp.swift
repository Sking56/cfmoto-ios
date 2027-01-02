import Combine
import SwiftUI
import UIKit

@main
struct Nav7MapLibreApp: App {
    var body: some Scene {
        WindowGroup {
            ProbeView()
        }
    }
}

@MainActor
private struct ProbeView: View {
    @Environment(\.scenePhase) private var phase
    @StateObject private var probe = SnapshotProbe()
    @StateObject private var location = Nav7Location()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("MapLibre snapshot probe").font(.title2.bold())
                if let image = probe.image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(2, contentMode: .fit)
                        .accessibilityLabel("Latest map snapshot")
                } else {
                    Rectangle().fill(.secondary.opacity(0.15))
                        .aspectRatio(2, contentMode: .fit)
                        .overlay { Text("800 × 400") }
                }
                HStack {
                    Button("Start") {
                        probe.updatePhase(phase)
                        if probe.start() { location.start() }
                    }
                    .disabled(probe.running)
                    Button("Stop") {
                        probe.stop()
                    }
                    .disabled(!probe.running)
                }
                Text("Location: \(location.status)")
                Text("Scene: \(String(describing: probe.phase))")
                Text("Protected data: \(probe.protectedDataAvailable ? "available" : "unavailable")")
                Text(probe.message)
                Text("Skipped ticks while busy: \(probe.skipped)")
                ForEach(ProbeBucket.allCases, id: \.self) { bucket in
                    if let metric = probe.metrics[bucket] {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(bucket.rawValue).font(.headline)
                            Text("Success \(metric.successes) · Failed \(metric.failures)")
                            Text(String(format: "Mean %.1f ms · Last %.1f ms · Max %.1f ms",
                                        metric.meanMilliseconds, metric.lastMilliseconds, metric.maxMilliseconds))
                                .font(.caption.monospacedDigit())
                        }
                    }
                }
                Text("Snapshots are attempted once per second while execution is available. iOS may suspend the app in the background or after locking. Protected-data notifications are an approximate lock signal. Each snapshot must start and finish in the same state to count there. Transitions count as inactive. The test stops after three minutes of execution or on the next wake.")
                    .font(.footnote)
            }
            .padding()
        }
        .safeAreaInset(edge: .bottom) {
            Text("OpenFreeMap © OpenMapTiles Data from OpenStreetMap")
                .font(.caption2)
                .frame(maxWidth: .infinity)
                .padding(8)
                .background(.regularMaterial)
        }
        .onAppear {
            probe.updatePhase(phase)
            #if DEBUG && targetEnvironment(simulator)
            if CommandLine.arguments.contains("-previewMapLibre") { probe.start() }
            #endif
        }
        .onChange(of: probe.running) { _, running in
            if !running { location.stop() }
        }
        .onChange(of: phase) { _, next in probe.updatePhase(next) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            probe.protectedDataChanged(available: false)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            probe.protectedDataChanged(available: true)
        }
    }
}
