#if NAV13
import CoreTransferable
import NavProjection
import SwiftUI
import UniformTypeIdentifiers

private struct RideReportExport: Transferable {
    let report: RideReport

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { item in
            try item.report.jsonData()
        }
    }
}

struct RideReportView: View {
    let diagnostics: BikeDiagnostics

    var body: some View {
        ShareLink(item: RideReportExport(report: diagnostics.rideReport),
                  preview: SharePreview("Ride performance summary")) {
            Label("Share performance summary", systemImage: "square.and.arrow.up")
        }
        Text("Exports aggregate measurements as JSON. No location, route or device identifiers are included.")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}
#endif
