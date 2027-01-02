#if NAV14
import SwiftUI
import PlannerState

/// Keep a one-shot request local to the empty search screen. A late fix
/// cannot replace a typed query, selected place, or another category.
struct NearbySearch: View {
    let model: PlannerModel
    let dismissKeyboard: () -> Void
    @Environment(\.scenePhase) private var phase
    @State private var category: String?
    @State private var issue: String?
    @State private var locator = OriginLocator()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NearbyPlacesView { name in
                guard category == nil, phase == .active else { return }
                dismissKeyboard()
                issue = nil
                category = name
            }
            .disabled(category != nil)
            if let category {
                HStack {
                    ProgressView().tint(PlannerStyle.mint)
                    Text("Finding nearby \(category)…")
                    Spacer()
                    Button("Cancel", action: cancel).tint(PlannerStyle.mint)
                }
                .font(.subheadline)
            }
            if let issue { Text(issue).font(.footnote).foregroundStyle(.orange) }
        }
        .task(id: category) {
            guard let name = category else { return }
            do {
                let center = try await locator.locate()
                try Task.checkCancellation()
                guard category == name, model.query.isEmpty, model.destination == nil,
                      !model.isDemo, phase == .active else {
                    if category == name { category = nil }
                    return
                }
                category = nil
                model.searchNearby(name, center: center)
            } catch {
                guard !Task.isCancelled, category == name else { return }
                category = nil
                if !(error is CancellationError) { issue = error.localizedDescription }
            }
        }
        .onDisappear(perform: cancel)
        .onChange(of: phase) { _, value in if value == .background { cancel() } }
    }

    private func cancel() {
        category = nil
        locator.cancel()
    }
}
#endif
