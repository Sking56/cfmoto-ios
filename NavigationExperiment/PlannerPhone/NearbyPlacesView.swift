#if NAV14
import SwiftUI

/// Quick searches supplied to the planner. Location access is managed by the caller.
struct NearbyPlacesView: View {
    let search: (String) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private struct Category: Identifiable {
        let title: String
        let query: String
        let icon: String
        var id: String { title }
    }

    private let categories = [
        Category(title: "Fuel", query: "gas stations", icon: "fuelpump.fill"),
        Category(title: "Parking", query: "parking", icon: "parkingsign.circle.fill"),
        Category(title: "Coffee", query: "coffee", icon: "cup.and.saucer.fill"),
        Category(title: "Food", query: "restaurants", icon: "fork.knife")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Nearby places", systemImage: "location.circle")
                .font(.headline)
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Text("Tap a category to use your current location for an Apple Maps nearby search.")
                .font(.footnote)
                .foregroundStyle(PlannerStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8),
                                     count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 8) {
                ForEach(categories) { category in
                    Button {
                        search(category.query)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: category.icon)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(PlannerStyle.mint)
                                .accessibilityHidden(true)
                            Text(category.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .background(PlannerStyle.midnight, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(PlannerStyle.line))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Search Apple Maps near your current location")
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(PlannerStyle.line))
    }
}
#endif
