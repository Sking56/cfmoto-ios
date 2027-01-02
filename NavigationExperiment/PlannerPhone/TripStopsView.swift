#if NAV15
import NavPlanning
import SwiftUI

/// Ordered stops for the phone planner. The owner applies each edit.
struct TripStopsView: View {
    let stops: [Destination]
    let active: Bool
    let locked: Bool
    let move: (Int, Int) -> Void
    let remove: (Int) -> Void
    let skip: () -> Void
    let clear: () -> Void

    @State private var confirmingSkip = false
    @State private var confirmingClear = false
    @State private var pendingSkip: Destination?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                PlannerSectionTitle(title: "Trip stops")
                Spacer()
                if !active && !stops.isEmpty {
                    Button {
                        confirmingClear = true
                    } label: {
                        Text("Clear all")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    .disabled(locked)
                }
            }

            if stops.isEmpty {
                Text("No stops added yet.")
                    .font(.subheadline)
                    .foregroundStyle(PlannerStyle.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 16))
            } else {
                VStack(spacing: 0) {
                    ForEach(stops.indices, id: \.self) { index in
                        if index > 0 {
                            Rectangle().fill(PlannerStyle.line).frame(height: 1)
                        }
                        stopRow(index)
                    }
                }
                .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 18))
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(PlannerStyle.line))
            }
        }
        .tint(PlannerStyle.mint)
        .confirmationDialog("Skip the active stop?", isPresented: $confirmingSkip, titleVisibility: .visible) {
            Button("Skip stop", role: .destructive) {
                if active && !locked && pendingSkip != nil && stops.first == pendingSkip { skip() }
                pendingSkip = nil
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Remove this stop from the active trip.")
        }
        .confirmationDialog("Clear all stops?", isPresented: $confirmingClear, titleVisibility: .visible) {
            Button("Clear stops", role: .destructive) {
                if !active && !locked { clear() }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func stopRow(_ index: Int) -> some View {
        let stop = stops[index]
        let current = active && index == 0
        let firstEditable = active ? 1 : 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 12) {
                Text("\(index + 1)")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(current ? PlannerStyle.midnight : PlannerStyle.mint)
                    .frame(width: 32, height: 32)
                    .background(current ? PlannerStyle.mint : PlannerStyle.line, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    if current {
                        Text("ACTIVE STOP")
                            .font(.caption2.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(PlannerStyle.mint)
                    }
                    Text(stop.name)
                        .font(.headline)
                        .foregroundStyle(.white)
                    if let address = stop.subtitle, !address.isEmpty {
                        Text(address)
                            .font(.subheadline)
                            .foregroundStyle(PlannerStyle.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(current ? "Active stop" : "Stop") \(index + 1), \(stop.name)\(stop.subtitle.map { ", " + $0 } ?? "")")
            }
            HStack(spacing: 4) {
                Spacer(minLength: 0)
                if current {
                    Button {
                        pendingSkip = stop
                        confirmingSkip = true
                    } label: {
                        Label("Skip", systemImage: "forward.end")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                            .padding(.horizontal, 8)
                    }
                    .disabled(locked)
                    .accessibilityLabel("Skip active stop \(stop.name)")
                } else {
                    Button {
                        guard !locked, index > firstEditable else { return }
                        move(index, index - 1)
                    } label: {
                        Image(systemName: "arrow.up")
                            .frame(width: 44, height: 44)
                    }
                    .disabled(locked || index <= firstEditable)
                    .accessibilityLabel("Move \(stop.name) up")
                    Button {
                        guard !locked, index + 1 < stops.count else { return }
                        move(index, index + 1)
                    } label: {
                        Image(systemName: "arrow.down")
                            .frame(width: 44, height: 44)
                    }
                    .disabled(locked || index + 1 >= stops.count)
                    .accessibilityLabel("Move \(stop.name) down")
                    Button(role: .destructive) {
                        if !locked { remove(index) }
                    } label: {
                        Image(systemName: "trash")
                            .frame(width: 44, height: 44)
                    }
                    .disabled(locked)
                    .accessibilityLabel("Remove \(stop.name)")
                }
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(current ? PlannerStyle.mint.opacity(0.06) : .clear)
    }
}
#endif
