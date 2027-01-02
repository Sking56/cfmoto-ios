import SwiftUI
import NavPlanning
import NavManeuvers
import NavProjection

@MainActor
struct LiveRideView: View {
    let route: RouteModel
    @Bindable var model: LiveRideModel

    @Environment(\.dismiss) private var dismiss
    @FocusState private var codeFocused: Bool
    @State private var code = ""
    @State private var consent = false

    init(route: RouteModel, model: LiveRideModel) {
        self.route = route
        self.model = model
    }

    #if NAV3
    private let sessionTitle = "Moving route test"
    private let startTitle = "Start moving route test"
    private let stopTitle = "Stop moving route test"
    private let sessionIcon = "location.north.line"
    private let networkDisclosure = "Use the code displayed on your Mac. The code is public. The unencrypted preview shows your route position and ride details. Use trusted Wi-Fi."
    private let consentText = "I agree to send route geometry, instructions, road names and speed to this Mac."
    #else
    private let sessionTitle = "Walking test"
    private let startTitle = "Start walking test"
    private let stopTitle = "Stop walking test"
    private let sessionIcon = "figure.walk"
    private let networkDisclosure = "Use the code displayed on your Mac. The code is public and the connection is unencrypted. Stay on trusted Wi-Fi."
    private let consentText = "I agree to send route instructions, road names and speed to this Mac."
    #endif

    private var validCode: Bool {
        code.utf8.count == 6 && code.utf8.allSatisfy {
            (48...57).contains($0) || (65...70).contains($0)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    introduction
                    if !model.busy {
                        receiverSetup
                    }
                    sessionStatus
                    cardPreview
                    measurements
                }
                .padding(20)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                sessionAction
            }
            .background(PlannerStyle.midnight.ignoresSafeArea())
            .foregroundStyle(.white)
            .navigationTitle(sessionTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .disabled(model.busy)
                }
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(model.busy)
    }

    private var sessionAction: some View {
        VStack {
            if model.busy {
                Button {
                    model.stop()
                } label: {
                    Label(stopTitle, systemImage: "stop.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Color.red.opacity(0.2), in: RoundedRectangle(cornerRadius: 15))
                }
                .foregroundStyle(.red)
            } else {
                Button {
                    guard validCode, consent else { return }
                    codeFocused = false
                    let receiverCode = code
                    code = ""
                    consent = false
                    model.start(route: route, code: receiverCode)
                } label: {
                    Label(startTitle, systemImage: sessionIcon)
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(validCode && consent ? PlannerStyle.midnight : PlannerStyle.muted)
                        .background(validCode && consent ? PlannerStyle.mint : PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 15))
                }
                .buttonStyle(.plain)
                .disabled(!validCode || !consent)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(PlannerStyle.midnight)
        .overlay(alignment: .top) { Divider().overlay(PlannerStyle.line) }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("NAVIGATION LAB", systemImage: "location.north.line")
                .font(.caption.weight(.bold))
                .tracking(1.5)
                .foregroundStyle(PlannerStyle.mint)
            Text(route.name)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text("Stay in Wi-Fi range. Walk only where safe. Location updates continue while locked.")
                .font(.subheadline)
                .foregroundStyle(PlannerStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
            Text("The test lasts up to 5 minutes. The preview goes only to your Mac. Nothing is projected to the bike.")
                .font(.subheadline)
                .foregroundStyle(PlannerStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var receiverSetup: some View {
        VStack(alignment: .leading, spacing: 12) {
            PlannerSectionTitle(title: "Mac receiver")
            SecureField("Six hex characters", text: $code)
                .font(.system(.title3, design: .monospaced))
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .privacySensitive()
                .focused($codeFocused)
                .submitLabel(.done)
                .onSubmit { codeFocused = false }
                .padding(12)
                .background(PlannerStyle.midnight, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(PlannerStyle.line))
                .onChange(of: code) { _, value in
                    consent = false
                    let normalized = String(value.uppercased().utf8
                        .filter { (48...57).contains($0) || (65...70).contains($0) }
                        .prefix(6)
                        .map { Character(UnicodeScalar($0)) })
                    if code != normalized { code = normalized }
                }
            Text(networkDisclosure)
                .font(.footnote)
                .foregroundStyle(PlannerStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
            Toggle(isOn: $consent) {
                Text(consentText)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .tint(PlannerStyle.mint)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 18))
    }

    private var sessionStatus: some View {
        VStack(alignment: .leading, spacing: 8) {
            PlannerSectionTitle(title: "Session")
            HStack(spacing: 10) {
                Circle()
                    .fill(model.busy ? PlannerStyle.mint : PlannerStyle.muted)
                    .frame(width: 9, height: 9)
                    .accessibilityHidden(true)
                Text(model.status)
                    .font(.headline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 18))
    }

    private var cardPreview: some View {
        VStack(alignment: .leading, spacing: 10) {
            PlannerSectionTitle(title: "Navigation preview")
            if let card = model.stats.card,
               let image = model.stats.preview ?? (try? ManeuverRenderer().render(card, theme: .dark, units: .imperial)) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(2, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("Current maneuver card")
                    .accessibilityValue(card.maneuver.instruction)
            } else {
                Text("The preview appears when the test starts.")
                    .font(.subheadline)
                    .foregroundStyle(PlannerStyle.muted)
            }
        }
    }

    private var measurements: some View {
        VStack(alignment: .leading, spacing: 10) {
            PlannerSectionTitle(title: "Local measurements")
            VStack(spacing: 10) {
                LabeledContent("Location fixes", value: String(model.fixes))
                LabeledContent("Longest GPS gap", value: String(format: "%.1f s", model.longestGap))
                LabeledContent("Next instruction", value: stepText)
                if let distance = model.stats.card?.progress.formattedDistanceToTurn(units: .imperial) {
                    LabeledContent("Distance to maneuver", value: distance)
                }
                LabeledContent("Cards rendered", value: String(model.stats.rendered))
                LabeledContent("Frames sent", value: String(model.stats.sent))
                LabeledContent("Transport", value: model.stats.streaming ? "Streaming" : "Idle")
            }
            .font(.subheadline)
            .monospacedDigit()
            .padding(16)
            .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 18))
        }
    }

    private var stepText: String {
        guard let progress = model.stats.card?.progress else { return "—" }
        switch progress.status {
        case .uncertain, .offRoute, .wrongWay: return "—"
        case .arrived: return "Arrived"
        case .tracking: break
        }
        guard route.steps.indices.contains(progress.stepIndex) else { return "Destination" }
        return "\(progress.stepIndex + 1) / \(route.steps.count)"
    }
}
