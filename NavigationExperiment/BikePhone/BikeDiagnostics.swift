import Foundation
import Observation
import SwiftUI
import UIKit
import NavProjection

@MainActor @Observable
final class BikeDiagnostics {
    private(set) var elapsed: TimeInterval = 0
    private(set) var batteryChange: Float?
    private(set) var thermalPeak: ProcessInfo.ThermalState = .nominal
    private(set) var fixes = 0
    private(set) var longestGap: TimeInterval = 0
    private(set) var retries = 0
    private(set) var rendered = 0
    private(set) var sent = 0
    private(set) var dashboard: DashboardStatus?
    private(set) var active = false

    @ObservationIgnored private var started: TimeInterval?
    @ObservationIgnored private var batteryStart: Float?
    @ObservationIgnored private var monitoringWasEnabled = false
    @ObservationIgnored private var previousRendered = 0
    @ObservationIgnored private var previousSent = 0
    @ObservationIgnored private var previousFixes = 0

    func begin() {
        if active { end() }
        elapsed = 0
        batteryChange = nil
        thermalPeak = ProcessInfo.processInfo.thermalState
        fixes = 0
        longestGap = 0
        retries = 0
        rendered = 0
        sent = 0
        dashboard = nil
        previousRendered = 0
        previousSent = 0
        previousFixes = 0
        monitoringWasEnabled = UIDevice.current.isBatteryMonitoringEnabled
        UIDevice.current.isBatteryMonitoringEnabled = true
        batteryStart = batteryLevel()
        started = ProcessInfo.processInfo.systemUptime
        active = true
    }

    func sample(stats: RideStats, fixes: Int, longestGap: TimeInterval) {
        guard active else { return }
        // A retry may have no transport snapshot yet. Keep the last evidence
        // until the new attempt supplies its own, including on reverify failure.
        if let status = stats.dashboard { dashboard = status }
        // A retry can restart any of the upstream counters.
        rendered += delta(stats.rendered, previous: previousRendered)
        sent += delta(stats.sent, previous: previousSent)
        self.fixes += delta(fixes, previous: previousFixes)
        previousRendered = max(0, stats.rendered)
        previousSent = max(0, stats.sent)
        previousFixes = max(0, fixes)
        if longestGap.isFinite { self.longestGap = max(self.longestGap, longestGap) }
        refresh()
    }

    func recordRetry() {
        guard active else { return }
        retries += 1
        previousRendered = 0
        previousSent = 0
    }

    func end() {
        guard active else { return }
        refresh()
        active = false
        started = nil
        batteryStart = nil
        UIDevice.current.isBatteryMonitoringEnabled = monitoringWasEnabled
    }

    private func delta(_ current: Int, previous: Int) -> Int {
        let value = max(0, current)
        return value >= previous ? value - previous : value
    }

    private func batteryLevel() -> Float? {
        let level = UIDevice.current.batteryLevel
        return level >= 0 ? level : nil
    }

    private func refresh() {
        if let started {
            elapsed = max(0, ProcessInfo.processInfo.systemUptime - started)
        }
        if let batteryStart, let level = batteryLevel() {
            batteryChange = level - batteryStart
        }
        let thermal = ProcessInfo.processInfo.thermalState
        if thermal.rawValue > thermalPeak.rawValue { thermalPeak = thermal }
    }

    var thermalDescription: String {
        switch thermalPeak {
        case .nominal: "Nominal"
        case .fair: "Fair"
        case .serious: "Serious"
        case .critical: "Critical"
        @unknown default: "Unknown"
        }
    }
}

struct BikeDiagnosticsView: View {
    let diagnostics: BikeDiagnostics

    var body: some View {
        Section("Ride diagnostics") {
            LabeledContent("Elapsed", value: duration(diagnostics.elapsed))
            LabeledContent("Battery change", value: batteryChange)
            LabeledContent("Peak thermal state", value: diagnostics.thermalDescription)
            LabeledContent("GPS fixes", value: String(diagnostics.fixes))
            LabeledContent("Longest GPS gap", value: String(format: "%.1f s", diagnostics.longestGap))
            LabeledContent("Frames rendered", value: String(diagnostics.rendered))
            LabeledContent("Frames sent", value: String(diagnostics.sent))
            LabeledContent("Retries", value: String(diagnostics.retries))
            if let dashboard = diagnostics.dashboard {
                LabeledContent("Dashboard phase", value: dashboard.phase.rawValue)
                LabeledContent("Wake accepted", value: dashboard.wakeAccepted ? "Yes" : "No")
                LabeledContent("Handshake", value: "\(dashboard.handshakeSteps)/\(dashboard.handshakeTotal)")
                LabeledContent("Video started", value: dashboard.videoStarted ? "Yes" : "No")
                LabeledContent("Video requested", value: dashboard.videoPulled ? "Yes" : "No")
                if let ms = dashboard.firstFrameMS {
                    LabeledContent("First frame", value: "\(ms) ms")
                }
                LabeledContent("Encoder resets", value: String(dashboard.encoderResets))
                if let phase = dashboard.failedDuring {
                    LabeledContent("Failed during", value: phase.rawValue)
                }
                if let failure = dashboard.failure {
                    LabeledContent("Dashboard failure", value: failure.rawValue)
                }
            }
        }
    }

    private var batteryChange: String {
        guard let change = diagnostics.batteryChange else { return "Unavailable" }
        return String(format: "%+.0f pp", Double(change) * 100)
    }

    private func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
