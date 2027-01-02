import AVFoundation
import SwiftUI
import VisionKit

@MainActor
struct BikePairingView: View {
    let pairing: BikePairing
    @Environment(\.scenePhase) private var scenePhase
    @State private var scanning = false
    @State private var requesting = false
    @State private var scannerIssue: String?
    @State private var requestID = UUID()
    @State private var visible = false
    @State private var pendingPresentation = false
    @State private var requestedRevision: Int?
    @State private var requestedPaired = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            #if ALPHA2
            alphaPairingControls
            #else
            Text("Bike pairing").font(.headline)
            if let scannerIssue {
                Text(scannerIssue).font(.footnote).foregroundStyle(.secondary)
            }
            if pairing.paired {
                Label("QR scanned successfully", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.green)
                    .accessibilityElement(children: .combine)
            }
            if !pairing.busy && !pairing.canScan {
                Text("To scan another dashboard, remove the app’s Wi-Fi configuration in Phone mirror first.")
                    .font(.footnote)
            }
            Text(pairing.status).font(.subheadline)
            HStack {
                Button(pairing.paired ? "Rescan QR" : "Scan QR", systemImage: "qrcode.viewfinder") { requestScan() }
                    .disabled(!pairing.canScan || requesting || pendingPresentation || scenePhase != .active)
                Button("Join Wi-Fi", systemImage: "wifi") { pairing.connect() }
                    .disabled(!pairing.paired || pairing.busy || scenePhase != .active)
            }
            .buttonStyle(.bordered)
            if pairing.busy || requesting { ProgressView() }
            #endif
        }
        .sheet(isPresented: $scanning) {
            let scan = requestID
            NavigationStack {
                BikeQRScanner(received: { payload in
                    guard requestID == scan, scanning else { return }
                    guard scenePhase == .active, requestIsCurrent else {
                        cancelScan()
                        return
                    }
                    cancelScan()
                    pairing.importPairing(payload)
                }, failed: {
                    guard requestID == scan, scanning else { return }
                    scannerIssue = "QR scanning could not continue."
                    cancelScan()
                })
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Scan dashboard QR")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { cancelScan() }
                    }
                }
            }
        }
        .onAppear { visible = true }
        .onDisappear {
            visible = false
            cancelScan()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                cancelScan()
            } else if phase == .active {
                presentIfReady()
            }
        }
        .onChange(of: pairing.revision) { _, _ in
            if !requestIsCurrent { cancelScan() }
        }
        .onChange(of: pairing.paired) { _, _ in
            if !requestIsCurrent { cancelScan() }
        }
        .onChange(of: pairing.busy) { _, busy in
            if busy { cancelScan() }
        }
    }

    #if ALPHA2
    private var alphaPairingControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            if pairing.busy {
                HStack(alignment: .top, spacing: 8) {
                    ProgressView()
                    Text(pairing.status).font(.headline)
                }
                .accessibilityElement(children: .combine)
            } else {
                Label(pairing.paired ? "Dashboard QR scanned" : "No dashboard scanned",
                      systemImage: pairing.paired ? "checkmark.circle.fill" : "qrcode.viewfinder")
                    .font(.headline)
                    .foregroundStyle(pairing.paired ? Color.green : Color.primary)
                if pairing.status != "Scan the dashboard QR code to pair." &&
                    pairing.status != "Tap Join Wi-Fi, or verify the dashboard if already connected." {
                    Text(pairing.status).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if let scannerIssue {
                Text(scannerIssue).font(.footnote).foregroundStyle(.secondary)
            }
            if !pairing.busy && !pairing.canScan {
                Text("Remove the app’s Wi-Fi configuration in Phone mirror before scanning another dashboard.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ViewThatFits(in: .horizontal) {
                HStack { scanButton; joinButton }
                VStack(alignment: .leading) { scanButton; joinButton }
            }
            .buttonStyle(.bordered)
            if requesting { ProgressView("Waiting for camera access") }
            Text(pairing.paired
                 ? "Join the dashboard Wi-Fi if needed. Stay connected even if iOS reports no internet. Starting projection checks the connection."
                 : "Scan the QR code shown on the parked dashboard to get started.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var scanButton: some View {
        Button {
            requestScan()
        } label: {
            Label(pairing.paired ? "Rescan QR" : "Scan QR", systemImage: "qrcode.viewfinder")
                .frame(minHeight: 44)
        }
        .disabled(!pairing.canScan || requesting || pendingPresentation || scenePhase != .active)
    }

    private var joinButton: some View {
        Button {
            pairing.connect()
        } label: {
            Label("Join Wi-Fi", systemImage: "wifi").frame(minHeight: 44)
        }
        .disabled(!pairing.paired || pairing.busy || scenePhase != .active)
    }
    #endif

    private var requestIsCurrent: Bool {
        visible && !pairing.busy && requestedRevision == pairing.revision &&
            requestedPaired == pairing.paired
    }

    private func cancelScan() {
        requestID = UUID()
        requesting = false
        pendingPresentation = false
        requestedRevision = nil
        scanning = false
    }

    private func presentIfReady() {
        guard pendingPresentation, scenePhase == .active else { return }
        guard requestIsCurrent else { cancelScan(); return }
        pendingPresentation = false
        guard DataScannerViewController.isAvailable else {
            scannerIssue = "QR scanning unavailable right now."
            cancelScan()
            return
        }
        scanning = true
    }

    private func requestScan() {
        guard visible, scenePhase == .active, !pairing.busy, !requesting,
              !pendingPresentation, !scanning else { return }
        scannerIssue = nil
        guard DataScannerViewController.isSupported else {
            scannerIssue = "QR scanning unavailable on this device."
            return
        }
        requesting = true
        requestedRevision = pairing.revision
        requestedPaired = pairing.paired
        let request = UUID()
        requestID = request
        Task { @MainActor in
            let authorized = await AVCaptureDevice.requestAccess(for: .video)
            guard requestID == request else { return }
            guard requestIsCurrent, scenePhase != .background else {
                cancelScan()
                return
            }
            requesting = false
            guard authorized else {
                scannerIssue = "Camera access denied. Check Settings."
                cancelScan()
                return
            }
            // The permission alert can leave the scene inactive until it is dismissed.
            pendingPresentation = true
            presentIfReady()
        }
    }
}

private struct BikeQRScanner: UIViewControllerRepresentable {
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
        coordinator.completed = true
        scanner.stopScanning()
        scanner.delegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let received: (String) -> Void
        let failed: () -> Void
        var completed = false

        init(received: @escaping (String) -> Void, failed: @escaping () -> Void) {
            self.received = received
            self.failed = failed
        }

        func fail() {
            guard !completed else { return }
            completed = true
            failed()
        }

        func dataScanner(_ scanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            scanner.stopScanning()
            fail()
        }

        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !completed else { return }
            for item in addedItems {
                if case .barcode(let barcode) = item, let payload = barcode.payloadStringValue {
                    completed = true
                    scanner.stopScanning()
                    received(payload)
                    return
                }
            }
        }
    }
}
