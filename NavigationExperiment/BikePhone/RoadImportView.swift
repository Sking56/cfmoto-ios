#if NAV6
import Foundation
import NavGeometry
import SwiftUI
import UniformTypeIdentifiers

/// Imports a road layer from a file selected by the rider. The owner controls its lifetime.
struct RoadImportView: View {
    @Binding var map: RoadMap?
    @State private var importing = false
    @State private var loading = false
    @State private var unsuccessful = false
    @State private var loadTask: Task<Void, Never>?
    @State private var generation = UUID()

    private var types: [UTType] {
        [.json, UTType(filenameExtension: "geojson") ?? .json]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(map == nil ? "Offline road layer off" : "Offline road layer on")
                .font(.headline)
            Text("Add a local GeoJSON road layer for this session. Choose only data you own or have permission to use.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Import road layer") {
                unsuccessful = false
                importing = true
            }
            .disabled(loading)
            if loading {
                ProgressView("Importing road layer")
                Button("Cancel import", role: .cancel) { cancelLoad() }
            }
            if unsuccessful {
                Text("The road layer could not be imported. Choose a valid GeoJSON file up to 4 MiB.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if map != nil {
                Button("Remove road layer", role: .destructive) {
                    cancelLoad()
                    map = nil
                }
            }
        }
        .buttonStyle(.borderless)
        .fileImporter(isPresented: $importing, allowedContentTypes: types) { result in
            switch result {
            case .success(let url):
                load(url)
            case .failure:
                // Dismissing the picker leaves the current layer unchanged.
                break
            }
        }
        .onDisappear { cancelLoad() }
    }

    @MainActor
    private func cancelLoad() {
        generation = UUID()
        loadTask?.cancel()
        loadTask = nil
        loading = false
    }

    @MainActor
    private func load(_ url: URL) {
        cancelLoad()
        let id = generation
        loading = true
        unsuccessful = false
        loadTask = Task { @MainActor in
            let worker = Task.detached(priority: .userInitiated) {
                try Self.readMap(url)
            }
            do {
                let imported = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: {
                    worker.cancel()
                }
                guard !Task.isCancelled, generation == id else { return }
                map = imported
            } catch {
                guard !Task.isCancelled, generation == id else { return }
                unsuccessful = true
            }
            if generation == id {
                loading = false
                loadTask = nil
            }
        }
    }

    private enum ImportFailure: Error {
        case tooLarge
    }

    private nonisolated static func readMap(_ url: URL) throws -> RoadMap {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let limit = 4 * 1024 * 1024
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while true {
            try Task.checkCancellation()
            let chunk = try handle.read(upToCount: min(64 * 1024, limit + 1 - data.count)) ?? Data()
            if chunk.isEmpty { break }
            data.append(chunk)
            guard data.count <= limit else { throw ImportFailure.tooLarge }
        }
        try Task.checkCancellation()
        let map = try RoadMap(geoJSON: data)
        try Task.checkCancellation()
        return map
    }
}
#endif
