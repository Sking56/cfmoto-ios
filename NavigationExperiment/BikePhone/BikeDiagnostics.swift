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

    #if NAV8
    #if NAV9
    var liveMap = false
    private(set) var longestWriteGap: TimeInterval?
    #endif
    var automaticMap = false
    private(set) var detailed = 0
    private(set) var routeOnly = 0
    private(set) var restorations = 0
    @ObservationIgnored private var previousMap = MapFrameCounts()
    private(set) var projectionEvidence = ProjectionEvidence()
    @ObservationIgnored private var lifecycleObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var lifecycleBoundary = true
    #endif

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
        #if NAV8
        #if NAV9
        longestWriteGap = nil
        liveMap = false
        #endif
        automaticMap = false
        detailed = 0
        routeOnly = 0
        restorations = 0
        previousMap = MapFrameCounts()
        projectionEvidence = ProjectionEvidence()
        lifecycleBoundary = true
        observeLifecycle()
        #endif
    }

    func sample(stats: RideStats, fixes: Int, longestGap: TimeInterval) {
        guard active else { return }
        // A retry may have no transport snapshot yet. Keep the last evidence
        // until the new attempt supplies its own, including on reverify failure.
        if let status = stats.dashboard {
            dashboard = status
            #if NAV9
            if let gap = status.longestVideoWriteGap {
                longestWriteGap = max(longestWriteGap ?? 0, gap)
            }
            #endif
        }
        // A retry can restart any of the upstream counters.
        rendered += delta(stats.rendered, previous: previousRendered)
        sent += delta(stats.sent, previous: previousSent)
        self.fixes += delta(fixes, previous: previousFixes)
        previousRendered = max(0, stats.rendered)
        previousSent = max(0, stats.sent)
        previousFixes = max(0, fixes)
        if longestGap.isFinite { self.longestGap = max(self.longestGap, longestGap) }
        #if NAV8
        detailed += delta(stats.mapFrames.detailed, previous: previousMap.detailed)
        routeOnly += delta(stats.mapFrames.routeOnly, previous: previousMap.routeOnly)
        restorations += delta(stats.mapFrames.restorations, previous: previousMap.restorations)
        previousMap = stats.mapFrames
        sampleProjection(stats: stats, fixes: fixes)
        #endif
        refresh()
    }

    func recordRetry() {
        guard active else { return }
        retries += 1
        previousRendered = 0
        previousSent = 0
        #if NAV8
        previousMap = MapFrameCounts()
        projectionEvidence.retry()
        lifecycleBoundary = true
        #endif
    }

    func end() {
        guard active else { return }
        refresh()
        active = false
        #if NAV8
        stopObservingLifecycle()
        lifecycleBoundary = true
        #endif
        started = nil
        batteryStart = nil
        UIDevice.current.isBatteryMonitoringEnabled = monitoringWasEnabled
    }

    #if NAV8
    private func observeLifecycle() {
        stopObservingLifecycle()
        let names: [Notification.Name] = [
            UIApplication.willResignActiveNotification,
            UIApplication.didBecomeActiveNotification,
            UIApplication.didEnterBackgroundNotification,
            UIApplication.willEnterForegroundNotification,
            UIApplication.protectedDataWillBecomeUnavailableNotification,
            UIApplication.protectedDataDidBecomeAvailableNotification
        ]
        lifecycleObservers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.lifecycleBoundary = true
                }
            }
        }
    }

    private func stopObservingLifecycle() {
        for observer in lifecycleObservers { NotificationCenter.default.removeObserver(observer) }
        lifecycleObservers.removeAll()
    }

    private func sampleProjection(stats: RideStats, fixes: Int) {
        let app = UIApplication.shared
        let state: ProjectionState
        if !app.isProtectedDataAvailable {
            state = .protectedDataUnavailable
        } else {
            switch app.applicationState {
            case .active: state = .foreground
            case .background: state = .background
            case .inactive: state = .inactive
            @unknown default: state = .inactive
            }
        }
        let uptime = ProcessInfo.processInfo.systemUptime
        if lifecycleBoundary {
            // Break the interval even if the app left and returned to the
            // same state between samples. The counters are current baselines.
            projectionEvidence.sample(sent: stats.sent, rendered: stats.rendered, fixes: fixes,
                                      state: .inactive, uptime: uptime)
            lifecycleBoundary = false
        }
        projectionEvidence.sample(sent: stats.sent, rendered: stats.rendered, fixes: fixes,
                                  state: state, uptime: uptime)
    }
    #endif

    #if NAV13
    /// Constructed only for the report view, from the counters already sampled.
    var rideReport: RideReport {
        let thermal: ReportThermalState
        switch thermalPeak {
        case .nominal: thermal = .nominal
        case .fair: thermal = .fair
        case .serious: thermal = .serious
        case .critical: thermal = .critical
        @unknown default: thermal = .unknown
        }
        #if NAV9
        let writeGap = longestWriteGap
        #else
        let writeGap: TimeInterval? = nil
        #endif
        #if NAV8
        let evidence: ProjectionEvidence? = projectionEvidence
        #else
        let evidence: ProjectionEvidence? = nil
        #endif
        return RideReport(elapsed: elapsed, rendered: rendered, sent: sent, fixes: fixes,
                          longestFixGap: longestGap, longestWriteGap: writeGap,
                          batteryChange: batteryChange, thermal: thermal, retries: retries,
                          evidence: evidence)
    }
    #endif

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
                    if failure == .encoderFailed, let detail = dashboard.encoderDetail {
                        LabeledContent("Encoder detail", value: detail.display)
                    }
                }
            }
        }
        #if NAV8
        Section {
            let evidence = diagnostics.projectionEvidence
            #if NAV9
            if let gap = diagnostics.longestWriteGap {
                LabeledContent("Longest video write gap", value: String(format: "%.3f s", gap))
            }
            #endif
            LabeledContent("Background frames sent", value: String(evidence.backgroundSent))
            LabeledContent("Background frames rendered", value: String(evidence.backgroundRendered))
            LabeledContent("Background fixes", value: String(evidence.backgroundFixes))
            LabeledContent("Protected-data frames sent", value: String(evidence.protectedSent))
            LabeledContent("Protected-data frames rendered", value: String(evidence.protectedRendered))
            LabeledContent("Protected-data fixes", value: String(evidence.protectedFixes))
            LabeledContent("Longest sampled send gap", value: String(format: "%.1f s", evidence.longestSendGap))
        } header: {
            Text("Projection samples")
        } footer: {
            Text("Protected data unavailable is a lock proxy. Counts and send gaps are estimates from periodic samples, not dashboard confirmation.")
        }
        #endif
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
