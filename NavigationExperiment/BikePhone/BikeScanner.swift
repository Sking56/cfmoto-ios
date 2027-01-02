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

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Bike pairing").font(.headline)
            Text(pairing.status).font(.subheadline)
            if let scannerIssue {
                Text(scannerIssue).font(.footnote).foregroundStyle(.secondary)
            }
            HStack {
                Button("Scan QR", systemImage: "qrcode.viewfinder") { requestScan() }
                    .disabled(pairing.busy || requesting || scenePhase != .active)
                Button("Join Wi-Fi", systemImage: "wifi") { pairing.connect() }
                    .disabled(!pairing.paired || pairing.busy || scenePhase != .active)
            }
            .buttonStyle(.bordered)
            if pairing.busy || requesting { ProgressView() }
        }
        .sheet(isPresented: $scanning) {
            NavigationStack {
                BikeQRScanner(received: { payload in
                    guard scanning, scenePhase == .active, !pairing.busy else {
                        scanning = false
                        return
                    }
                    pairing.importPairing(payload)
                    scanning = false
                }, failed: {
                    scannerIssue = "QR scanning could not continue."
                    scanning = false
                })
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Scan dashboard QR")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { scanning = false }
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
            if phase == .background { cancelScan() }
        }
    }

    private func cancelScan() {
        requestID = UUID()
        requesting = false
        scanning = false
    }

    private func requestScan() {
        guard visible, !pairing.busy, !requesting else { return }
        scannerIssue = nil
        guard DataScannerViewController.isSupported else {
            scannerIssue = "QR scanning unavailable on this device."
            return
        }
        requesting = true
        let request = UUID()
        requestID = request
        Task { @MainActor in
            let authorized = await AVCaptureDevice.requestAccess(for: .video)
            guard requestID == request, visible else { return }
            requesting = false
            guard authorized else {
                scannerIssue = "Camera access denied. Check Settings."
                return
            }
            guard scenePhase == .active, !pairing.busy, DataScannerViewController.isAvailable else {
                scannerIssue = "QR scanning unavailable right now."
                return
            }
            scanning = true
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
