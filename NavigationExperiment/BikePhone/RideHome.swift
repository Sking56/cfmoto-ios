#if NAV13
import SwiftUI

/// Entry point for the two dashboard experiences. Connection and consent
/// remain in the destination flows.
struct RideHome: View {
    let navigate: () -> Void
    let mirror: () -> Void

    var body: some View {
        #if ALPHA2
        alphaHome
        #else
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 9) {
                    Image(systemName: "location.north.fill")
                        .font(.system(size: 16, weight: .bold))
                        .rotationEffect(.degrees(35))
                    Text("RIDE DISPLAY")
                        .font(.caption.weight(.bold))
                        .tracking(2)
                }
                .foregroundStyle(PlannerStyle.mint)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 7) {
                    Text("Choose your view")
                        .font(.largeTitle.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    Text("Select what to show on your dashboard.")
                        .font(.subheadline)
                        .foregroundStyle(PlannerStyle.muted)
                }

                RideHomeRouteArt()
                    .frame(height: 142)
                    .clipShape(RoundedRectangle(cornerRadius: 22))
                    .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(PlannerStyle.line))
                    .accessibilityHidden(true)

                VStack(spacing: 12) {
                    modeButton(.navigation, action: navigate)
                    modeButton(.mirror, action: mirror)
                }

                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "lock.shield")
                        .foregroundStyle(PlannerStyle.mint)
                        .font(.subheadline.weight(.semibold))
                    Text("Connect only to a dashboard you trust.")
                        .font(.footnote)
                        .foregroundStyle(PlannerStyle.muted)
                }
                .padding(.horizontal, 3)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(.white)
        .background(PlannerStyle.midnight.ignoresSafeArea())
        .preferredColorScheme(.dark)
        #endif
    }

    #if ALPHA2
    private var alphaHome: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 10) {
                    Image(systemName: "location.north.fill")
                        .font(.title3.weight(.bold))
                        .rotationEffect(.degrees(35))
                        .accessibilityHidden(true)
                    Text("Ride Display")
                        .font(.title2.weight(.heavy))
                    Spacer(minLength: 4)
                    Text("Alpha 2")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(PlannerStyle.line, in: Capsule())
                }
                .foregroundStyle(PlannerStyle.mint)

                RideDisplayArtwork()
                    .frame(height: 172)
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Choose your view")
                        .font(.largeTitle.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    Text("Pick what your dashboard displays.")
                        .font(.body)
                        .foregroundStyle(PlannerStyle.muted)
                }

                VStack(spacing: 12) {
                    alphaMode(.navigation, symbol: "map", detail: "Map and directions. You can lock your phone after setup.", action: navigate)
                    alphaMode(.mirror, symbol: "display", detail: "Share your full phone display. Keep the screen on.", action: mirror)
                }

                Label {
                    Text("Dashboard video is unencrypted. Connect only to a dashboard you trust.")
                        .font(.footnote)
                        .foregroundStyle(PlannerStyle.muted)
                } icon: {
                    Image(systemName: "lock.shield")
                        .foregroundStyle(PlannerStyle.mint)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(22)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(.white)
        .background(PlannerStyle.midnight.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private func alphaMode(_ mode: Mode, symbol: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: symbol)
                    .font(.title2.weight(.medium))
                    .foregroundStyle(PlannerStyle.mint)
                    .frame(width: 44, height: 44)
                    .background(PlannerStyle.line, in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(mode.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(PlannerStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(PlannerStyle.mint)
                    .accessibilityHidden(true)
            }
            .padding(16)
            .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(PlannerStyle.line))
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
    #endif

    private enum Mode {
        case navigation, mirror

        var title: String { self == .navigation ? "Navigation" : "Phone mirror" }
        var detail: String {
            self == .navigation ? "Map and directions. Lock the phone after setup." :
                "Share the full phone display. Keep the screen on."
        }
        var symbol: String { self == .navigation ? "map" : "display" }
        var tag: String { self == .navigation ? "LOCK-SCREEN READY" : "FULL DISPLAY" }
    }

    private func modeButton(_ mode: Mode, action: @escaping () -> Void) -> some View {
        let selected = mode == .navigation
        return Button(action: action) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(selected ? PlannerStyle.midnight : PlannerStyle.mint)
                    .frame(width: 48, height: 48)
                    .background(selected ? PlannerStyle.mint : PlannerStyle.line,
                                in: RoundedRectangle(cornerRadius: 15))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(mode.tag)
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.1)
                        .foregroundStyle(PlannerStyle.mint)
                    Text(mode.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                    Text(mode.detail)
                        .font(.subheadline)
                        .foregroundStyle(PlannerStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(PlannerStyle.muted)
                    .accessibilityHidden(true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PlannerStyle.panel, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20)
                .strokeBorder(selected ? PlannerStyle.mint.opacity(0.55) : PlannerStyle.line, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

#if ALPHA2
/// A locally drawn winding route and elevation contours.
private struct RideDisplayArtwork: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * w, y: y * h) }
            func line(_ path: Path, _ color: Color, _ width: CGFloat) {
                context.stroke(path, with: .color(color),
                               style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            for i in 0..<20 {
                let d = CGFloat(i) * 0.075 - 0.35
                var contour = Path()
                contour.move(to: p(-0.1, d))
                contour.addCurve(to: p(0.48, d + 0.17),
                                 control1: p(0.16, d - 0.32), control2: p(0.25, d + 0.42))
                contour.addCurve(to: p(1.1, d - 0.18),
                                 control1: p(0.72, d - 0.16), control2: p(0.85, d + 0.07))
                line(contour, PlannerStyle.mint.opacity(0.14), 0.8)
            }
            var route = Path()
            route.move(to: p(0.10, 0.80))
            route.addCurve(to: p(0.38, 0.52), control1: p(0.18, 0.82), control2: p(0.22, 0.42))
            route.addCurve(to: p(0.62, 0.66), control1: p(0.49, 0.57), control2: p(0.52, 0.84))
            route.addCurve(to: p(0.87, 0.20), control1: p(0.75, 0.48), control2: p(0.70, 0.24))
            line(route, PlannerStyle.mint.opacity(0.13), 16)
            line(route, PlannerStyle.mint.opacity(0.32), 7)
            line(route, PlannerStyle.mint, 3)
            for point in [p(0.10, 0.80), p(0.87, 0.20)] {
                let ring = Path(ellipseIn: CGRect(x: point.x - 6, y: point.y - 6, width: 12, height: 12))
                context.fill(ring, with: .color(PlannerStyle.midnight))
                line(ring, PlannerStyle.mint, 2)
            }
        }
        .background(LinearGradient(colors: [PlannerStyle.panel, PlannerStyle.midnight],
                                   startPoint: .topTrailing, endPoint: .bottomLeading))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(PlannerStyle.line))
    }
}
#endif

/// Abstract map artwork, drawn locally at the size of the header.
private struct RideHomeRouteArt: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * w, y: y * h) }
            func stroke(_ path: Path, color: Color, width: CGFloat) {
                context.stroke(path, with: .color(color),
                               style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }

            // Offset contour lines give the header a quiet cartographic texture.
            for index in 0..<14 {
                let y = CGFloat(index) * 0.13 - 0.38
                var contour = Path()
                contour.move(to: point(-0.12, y))
                contour.addCurve(to: point(0.52, y + 0.22),
                                 control1: point(0.15, y - 0.32), control2: point(0.26, y + 0.48))
                contour.addCurve(to: point(1.12, y - 0.10),
                                 control1: point(0.76, y - 0.05), control2: point(0.82, y - 0.36))
                stroke(contour, color: PlannerStyle.line.opacity(0.9), width: 0.8)
            }

            var route = Path()
            route.move(to: point(0.09, 0.83))
            route.addCurve(to: point(0.43, 0.46),
                           control1: point(0.23, 0.83), control2: point(0.25, 0.46))
            route.addCurve(to: point(0.72, 0.28),
                           control1: point(0.59, 0.46), control2: point(0.56, 0.28))
            route.addQuadCurve(to: point(0.88, 0.17), control: point(0.81, 0.28))
            stroke(route, color: PlannerStyle.mint.opacity(0.13), width: 14)
            stroke(route, color: PlannerStyle.mint, width: 3)

            let origin = point(0.09, 0.83)
            let destination = point(0.88, 0.17)
            for p in [origin, destination] {
                let ring = Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12))
                context.fill(ring, with: .color(PlannerStyle.midnight))
                stroke(ring, color: PlannerStyle.mint, width: 2.5)
            }
            let car = point(0.43, 0.46)
            var arrow = Path()
            arrow.move(to: CGPoint(x: car.x + 9, y: car.y))
            arrow.addLine(to: CGPoint(x: car.x - 7, y: car.y - 8))
            arrow.addLine(to: CGPoint(x: car.x - 3, y: car.y))
            arrow.addLine(to: CGPoint(x: car.x - 7, y: car.y + 8))
            arrow.closeSubpath()
            context.fill(arrow, with: .color(PlannerStyle.mint))
        }
        .background {
            LinearGradient(colors: [PlannerStyle.panel, PlannerStyle.midnight],
                           startPoint: .topTrailing, endPoint: .bottomLeading)
        }
    }
}
#endif
