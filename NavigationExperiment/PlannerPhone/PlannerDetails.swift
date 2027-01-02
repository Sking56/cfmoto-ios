import SwiftUI
import NavPlanning

enum PlannerStyle {
    static let midnight = Color(red: 9 / 255, green: 19 / 255, blue: 24 / 255)
    static let mint = Color(red: 73 / 255, green: 235 / 255, blue: 205 / 255)
    static let panel = Color(red: 19 / 255, green: 32 / 255, blue: 39 / 255)
    static let line = Color(red: 42 / 255, green: 59 / 255, blue: 66 / 255)
    static let muted = Color(red: 166 / 255, green: 183 / 255, blue: 190 / 255)
}

struct PlannerSectionTitle: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(.caption.weight(.bold))
            .tracking(1.5)
            .foregroundStyle(PlannerStyle.mint)
            .accessibilityAddTraits(.isHeader)
    }
}

#if NAV12
struct DashboardHomeCard: View {
    let rideStatus: String
    let projecting: Bool
    let guiding: Bool
    let open: (() -> Void)?
    let stop: (() -> Void)?
    let endGuidance: (() -> Void)?

    private var status: String {
        rideStatus == "Ready" ? "Dashboard ready to set up" : rideStatus
    }

    #if ALPHA2
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: projecting ? "display" : "cable.connector")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(PlannerStyle.mint)
                    .frame(width: 40, height: 40)
                    .background(PlannerStyle.mint.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Dashboard")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(PlannerStyle.mint)
                        .accessibilityAddTraits(.isHeader)
                    Text(status).font(.headline)
                }
                Spacer(minLength: 0)
            }
            Text(projecting
                 ? (guiding ? "End guidance to keep the map on the dashboard." : "Search while parked to add a destination.")
                 : "Connect for a map first, then add a destination.")
                .font(.subheadline)
                .foregroundStyle(PlannerStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
            if let open {
                Button(action: open) {
                    Label(projecting ? "Show projection" : "Set up dashboard", systemImage: "arrow.up.right")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(PlannerStyle.midnight)
                        .background(PlannerStyle.mint, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
            if projecting {
                if guiding, let endGuidance {
                    Button(action: endGuidance) {
                        Label("End guidance", systemImage: "map")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered).tint(PlannerStyle.mint)
                    .accessibilityHint("Ends the route and keeps projecting the map.")
                }
                if let stop {
                    Button(role: .destructive, action: stop) {
                        Label("Stop projection", systemImage: "stop.circle")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityHint("Stops sending the dashboard display.")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(PlannerStyle.mint.opacity(0.3)))
    }
    #else
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: projecting ? "display" : "cable.connector")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(PlannerStyle.mint)
                    .frame(width: 48, height: 48)
                    .background(PlannerStyle.mint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("DASHBOARD")
                        .font(.caption2.weight(.bold))
                        .tracking(1.6)
                        .foregroundStyle(PlannerStyle.mint)
                    Text(status).font(.headline)
                    Text(projecting ? "Search on your phone to change the route." : "Connect for a map first, then add a destination.")
                        .font(.subheadline)
                        .foregroundStyle(PlannerStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if let open {
                Button(action: open) {
                    Label(projecting ? "Show projection" : "Set up dashboard", systemImage: "arrow.up.right")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .foregroundStyle(PlannerStyle.midnight)
                        .background(PlannerStyle.mint, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
            if projecting {
                HStack {
                    if guiding, let endGuidance {
                        Button("End guidance", action: endGuidance)
                    }
                    Spacer(minLength: 8)
                    if let stop {
                        Button("Stop projection", role: .destructive, action: stop)
                    }
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(PlannerStyle.mint.opacity(0.3)))
    }
    #endif
}
#endif

struct PlannerLanding: View {
    let isDemo: Bool
    let toggleDemo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            RouteMotif()
                .frame(height: 116)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text("Plan your next ride")
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("Find a destination to explore routes and preview the steps ahead.")
                    .font(.subheadline)
                    .foregroundStyle(PlannerStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: toggleDemo) {
                Label(isDemo ? "Switch to live planning" : "Try sample destinations", systemImage: "arrow.triangle.2.circlepath")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(PlannerStyle.mint)
                    .frame(minHeight: 44)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(PlannerStyle.line))
    }
}

private struct RouteMotif: View {
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            ZStack {
                Path { path in
                    for index in 0...8 {
                        let x = width * CGFloat(index) / 8
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: height))
                    }
                    for index in 0...4 {
                        let y = height * CGFloat(index) / 4
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: width, y: y))
                    }
                }
                .stroke(PlannerStyle.line, lineWidth: 0.5)
                Path { path in
                    path.move(to: CGPoint(x: width * 0.09, y: height * 0.78))
                    path.addLine(to: CGPoint(x: width * 0.35, y: height * 0.78))
                    path.addQuadCurve(to: CGPoint(x: width * 0.48, y: height * 0.48),
                                      control: CGPoint(x: width * 0.48, y: height * 0.78))
                    path.addQuadCurve(to: CGPoint(x: width * 0.62, y: height * 0.25),
                                      control: CGPoint(x: width * 0.48, y: height * 0.25))
                    path.addLine(to: CGPoint(x: width * 0.89, y: height * 0.25))
                }
                .stroke(PlannerStyle.mint, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                Circle().fill(PlannerStyle.midnight)
                    .overlay(Circle().strokeBorder(PlannerStyle.mint, lineWidth: 3))
                    .frame(width: 13, height: 13)
                    .position(x: width * 0.09, y: height * 0.78)
                Image(systemName: "location.north.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(PlannerStyle.midnight)
                    .frame(width: 34, height: 34)
                    .background(PlannerStyle.mint, in: Circle())
                    .position(x: width * 0.89, y: height * 0.25)
            }
        }
    }
}

struct PlannerMessage: View {
    let text: String
    let retry: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(PlannerStyle.mint)
            Text(text)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Retry", action: retry)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(PlannerStyle.mint)
                .frame(minHeight: 44)
        }
        .padding(14)
        .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct PlannerRouteChoices: View {
    @Environment(\.metricPlannerDistances) private var metric
    let routes: [RouteModel]
    let selectedIndex: Int
    let select: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PlannerSectionTitle(title: "Route options")
            ForEach(Array(routes.enumerated()), id: \.offset) { index, route in
                Button {
                    select(index)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: selectedIndex == index ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selectedIndex == index ? PlannerStyle.mint : PlannerStyle.muted)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(route.name)
                                .font(.headline)
                                .foregroundStyle(.white)
                            Text("\(PlannerFormat.minutes(route.expectedTravelTime)) min · \(PlannerFormat.distance(route.totalDistance, metric: metric))")
                                .font(.subheadline)
                                .foregroundStyle(PlannerStyle.muted)
                            Text("Arrival \(Date.now.addingTimeInterval(route.expectedTravelTime), style: .time)")
                                .font(.subheadline)
                                .foregroundStyle(PlannerStyle.muted)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                    .padding(.horizontal, 14)
                    .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(selectedIndex == index ? PlannerStyle.mint : PlannerStyle.line))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selectedIndex == index ? .isSelected : [])
            }
        }
    }
}

struct PlannerSteps: View {
    @Environment(\.metricPlannerDistances) private var metric
    let route: RouteModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PlannerSectionTitle(title: "Instructions")
            Text("Static steps preview")
                .font(.subheadline)
                .foregroundStyle(PlannerStyle.muted)
            ForEach(Array(route.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(index + 1)")
                        .font(.caption.bold())
                        .foregroundStyle(PlannerStyle.midnight)
                        .frame(width: 28, height: 28)
                        .background(PlannerStyle.mint, in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(step.instruction.isEmpty ? "Continue" : step.instruction).font(.headline)
                        Text("\(PlannerFormat.distance(step.distance, metric: metric))")
                            .font(.subheadline)
                            .foregroundStyle(PlannerStyle.muted)
                        if let notice = step.notice {
                            Text(notice).font(.footnote).foregroundStyle(PlannerStyle.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
                .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }
}

extension EnvironmentValues {
    @Entry var metricPlannerDistances = false
}

private enum PlannerFormat {
    static func distance(_ meters: Double, metric: Bool) -> String {
        (meters / (metric ? 1000 : 1_609.344)).formatted(.number.precision(.fractionLength(1))) + (metric ? " km" : " mi")
    }

    static func minutes(_ seconds: Double) -> String {
        max(1, ceil(seconds / 60)).formatted(.number.precision(.fractionLength(0)))
    }
}
