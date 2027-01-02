import CoreGraphics
import CoreText
import Foundation

public struct ManeuverRenderer {
    public enum RenderError: Error {
        case drawingContext
        case imageCreation
    }

    public init() {}

    public func render(_ card: DashboardCard, theme: CardTheme, units: RideUnits) throws -> CGImage {
        guard let context = CGContext(
            data: nil, width: 800, height: 400, bitsPerComponent: 8, bytesPerRow: 800 * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw RenderError.drawingContext }

        let palette = Palette(theme: theme)
        let canvas = Canvas(context: context)
        // All drawing helpers use top-left pixel coordinates.
        context.translateBy(x: 0, y: 400)
        context.scaleBy(x: 1, y: -1)
        canvas.box(0, 0, 800, 400, radius: 0, color: palette.background)
        canvas.box(24, 19, 5, 24, radius: 2, color: palette.accent)
        canvas.text("NAVIGATION", x: 40, baseline: 39, size: 19, color: palette.accent, bold: true)
        canvas.text("ROUTE PREVIEW", x: 600, baseline: 38, size: 15, color: palette.secondary, bold: true, width: 176, right: true)

        let presentation = Presentation(status: card.progress.status, kind: card.maneuver.kind)
        let highlight = presentation.warning ? palette.warning : palette.accent
        canvas.box(24, 55, 752, 244, radius: 22, color: palette.border)
        canvas.box(26, 57, 748, 240, radius: 20, color: palette.panel)
        canvas.box(268, 81, 2, 192, radius: 1, color: palette.border)
        canvas.arrow(presentation.kind, warning: presentation.warning, x: 55, y: 94, size: 178, color: highlight)

        canvas.text(presentation.label, x: 294, baseline: 91, size: 18, color: highlight, bold: true, width: 448)
        let distance = DistanceText.turn(card.progress.distanceToTurn, units: units)
        if presentation.override {
            canvas.text(presentation.headline, x: 292, baseline: 169, size: 50,
                        color: palette.primary, bold: true, width: 452)
        } else {
            let numberWidth = canvas.text(distance.value, x: 292, baseline: 177, size: 76,
                                          color: palette.primary, bold: true, width: 332)
            canvas.text(distance.unit, x: 304 + numberWidth, baseline: 175, size: 29,
                        color: palette.secondary, bold: true, width: max(1, 750 - 304 - numberWidth))
        }
        canvas.box(294, 196, 448, 2, radius: 1, color: palette.border)
        let road = card.maneuver.road?.trimmingCharacters(in: .whitespacesAndNewlines)
        if presentation.override {
            canvas.text(presentation.detail, x: 294, baseline: 237, size: 28,
                        color: palette.primary, bold: true, width: 448)
        } else if let road, !road.isEmpty {
            canvas.wrappedText(road, x: 294, baseline: 231, size: 28, width: 448,
                               lineHeight: 25, maxLines: 1, color: palette.primary, bold: true)
            canvas.wrappedText(card.maneuver.instruction, x: 294, baseline: 254, size: 17, width: 448,
                               lineHeight: 22, maxLines: 2, color: palette.secondary)
        } else {
            canvas.wrappedText(card.maneuver.instruction, x: 294, baseline: 229, size: 23, width: 448,
                               lineHeight: 29, maxLines: 2, color: palette.primary, bold: true)
        }

        canvas.box(24, 313, 752, 69, radius: 17, color: palette.panel)
        canvas.box(266, 326, 1, 42, radius: 0, color: palette.border)
        canvas.box(515, 326, 1, 42, radius: 0, color: palette.border)
        let guidanceReliable = card.progress.status == .tracking || card.progress.status == .arrived
        let speed = card.progress.status == .uncertain ? "—" : DistanceText.speed(card.progress.speed, units: units)
        let remaining = guidanceReliable ? DistanceText.remaining(card.progress.remaining, units: units) : "—"
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        let eta = guidanceReliable && card.arrival.timeIntervalSinceReferenceDate.isFinite
            ? formatter.string(from: card.arrival) : "—"
        for (x, label, value) in [(42.0, "SPEED", speed), (286.0, "ETA", eta), (536.0, "REMAINING", remaining)] {
            canvas.text(label, x: x, baseline: 334, size: 12, color: palette.secondary, bold: true)
            canvas.text(value, x: x, baseline: 365, size: 24, color: palette.primary, bold: true, width: 220)
        }

        guard let image = context.makeImage() else { throw RenderError.imageCreation }
        return image
    }
}

private struct Presentation {
    let kind: TurnKind
    let label: String
    let headline: String
    let detail: String
    let override: Bool
    let warning: Bool

    init(status: RideStatus, kind: TurnKind) {
        switch status {
        case .offRoute:
            self = Self.alert("OFF ROUTE", "Check route", "Return to the planned route")
        case .wrongWay:
            self = Self.alert("WRONG WAY", "Check direction", "Verify your direction of travel")
        case .uncertain:
            self = Self.alert("POSITION UNCERTAIN", "Location unclear", "Waiting for a reliable position")
        case .arrived:
            self = Self(kind: .arrive, label: "ARRIVED", headline: "Destination reached",
                        detail: "Ride complete", override: true, warning: false)
        case .tracking:
            self = Self(kind: kind, label: Self.label(for: kind), headline: "", detail: "",
                        override: false, warning: false)
        }
    }

    private init(kind: TurnKind, label: String, headline: String, detail: String, override: Bool, warning: Bool) {
        self.kind = kind
        self.label = label
        self.headline = headline
        self.detail = detail
        self.override = override
        self.warning = warning
    }

    private static func alert(_ label: String, _ headline: String, _ detail: String) -> Self {
        Self(kind: .unknown, label: label, headline: headline, detail: detail, override: true, warning: true)
    }

    private static func label(for kind: TurnKind) -> String {
        switch kind {
        case .straight: "CONTINUE"
        case .left: "TURN LEFT"
        case .right: "TURN RIGHT"
        case .slightLeft: "BEAR LEFT"
        case .slightRight: "BEAR RIGHT"
        case .sharpLeft: "SHARP LEFT"
        case .sharpRight: "SHARP RIGHT"
        case .uTurn: "U-TURN"
        case .roundabout: "ROUNDABOUT"
        case .exitLeft: "EXIT LEFT"
        case .exitRight: "EXIT RIGHT"
        case .arrive: "DESTINATION"
        case .unknown: "NEXT MANEUVER"
        }
    }
}

extension RideProgress {
    public func formattedDistanceToTurn(units: RideUnits) -> String? {
        guard status == .tracking, distanceToTurn.isFinite, distanceToTurn >= 0 else { return nil }
        return DistanceText.remaining(distanceToTurn, units: units)
    }
}

private enum DistanceText {
    private static func clean(_ value: Double) -> Double? {
        guard value.isFinite, value >= 0 else { return nil }
        return min(value, 1_000_000_000)
    }

    static func turn(_ meters: Double, units: RideUnits) -> (value: String, unit: String) {
        guard let m = clean(meters) else { return ("—", "") }
        switch units {
        case .metric:
            if m >= 1000 { return (String(format: "%.1f", m / 1000), "km") }
            return (String(Int(m.rounded())), "m")
        case .imperial:
            if m >= 402.336 { return (String(format: "%.1f", m / 1609.344), "mi") }
            return (String(Int((m * 3.28084).rounded())), "ft")
        }
    }

    static func remaining(_ meters: Double, units: RideUnits) -> String {
        let text = turn(meters, units: units)
        return text.unit.isEmpty ? text.value : "\(text.value) \(text.unit)"
    }

    static func speed(_ metersPerSecond: Double?, units: RideUnits) -> String {
        guard let value = metersPerSecond, let speed = clean(value) else { return "—" }
        let factor = units == .metric ? 3.6 : 2.236936
        return "\(Int((speed * factor).rounded())) \(units == .metric ? "km/h" : "mph")"
    }
}

private struct Palette {
    let background: CGColor
    let panel: CGColor
    let border: CGColor
    let primary: CGColor
    let secondary: CGColor
    let accent: CGColor
    let warning: CGColor

    init(theme: CardTheme) {
        func rgb(_ r: Int, _ g: Int, _ b: Int) -> CGColor {
            CGColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
        }
        switch theme {
        case .dark:
            background = rgb(9, 19, 24)
            panel = rgb(18, 34, 41)
            border = rgb(40, 65, 73)
            primary = rgb(250, 253, 255)
            secondary = rgb(163, 186, 195)
            accent = rgb(73, 235, 205)
            warning = rgb(255, 185, 76)
        case .daylight:
            background = rgb(231, 239, 242)
            panel = rgb(255, 255, 255)
            border = rgb(189, 207, 214)
            primary = rgb(9, 25, 32)
            secondary = rgb(64, 88, 99)
            accent = rgb(0, 106, 91)
            warning = rgb(151, 66, 0)
        }
    }
}

private struct Canvas {
    let context: CGContext

    func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, radius: CGFloat, color: CGColor) {
        context.setFillColor(color)
        context.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: height),
                               cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
    }

    @discardableResult
    func text(_ string: String, x: CGFloat, baseline: CGFloat, size: CGFloat, color: CGColor,
              bold: Bool = false, width: CGFloat = 1000, right: Bool = false) -> CGFloat {
        let fontName = (bold ? "HelveticaNeue-Bold" : "HelveticaNeue") as CFString
        func line(_ size: CGFloat) -> CTLine {
            let font = CTFontCreateWithName(fontName, size, nil)
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
            ]
            return CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
        }
        var textLine = line(size)
        var measured = CGFloat(CTLineGetTypographicBounds(textLine, nil, nil, nil))
        if measured > width, measured > 0 {
            textLine = line(size * width / measured)
            measured = CGFloat(CTLineGetTypographicBounds(textLine, nil, nil, nil))
        }
        context.saveGState()
        context.translateBy(x: right ? x + width - measured : x, y: baseline)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.textPosition = .zero
        CTLineDraw(textLine, context)
        context.restoreGState()
        return measured
    }

    /// Wrap at word boundaries and use an ellipsis when the available lines are full.
    func wrappedText(_ string: String, x: CGFloat, baseline: CGFloat, size: CGFloat, width: CGFloat,
                     lineHeight: CGFloat, maxLines: Int, color: CGColor, bold: Bool = false) {
        let font = CTFontCreateWithName((bold ? "HelveticaNeue-Bold" : "HelveticaNeue") as CFString, size, nil)
        func measure(_ value: String) -> CGFloat {
            let attributes = [NSAttributedString.Key(kCTFontAttributeName as String): font]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: attributes))
            return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        }
        let normalized = string.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        var rest = normalized[...]
        for index in 0..<maxLines where !rest.isEmpty {
            var end = rest.endIndex
            if measure(String(rest)) > width {
                end = rest.startIndex
                while end < rest.endIndex {
                    let next = rest.index(after: end)
                    if measure(String(rest[..<next]) + (index == maxLines - 1 ? "…" : "")) > width { break }
                    end = next
                }
                if index < maxLines - 1, let space = rest[..<end].lastIndex(of: " ") {
                    end = space
                }
            }
            var line = String(rest[..<end]).trimmingCharacters(in: .whitespaces)
            if end < rest.endIndex && index == maxLines - 1 { line += "…" }
            text(line, x: x, baseline: baseline + CGFloat(index) * lineHeight, size: size,
                 color: color, bold: bold, width: width)
            rest = rest[end...].drop(while: { $0.isWhitespace })
        }
    }

    func arrow(_ kind: TurnKind, warning: Bool, x: CGFloat, y: CGFloat, size: CGFloat, color: CGColor) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: x, y: y)
        context.scaleBy(x: size / 160, y: size / 160)
        context.setStrokeColor(color)
        context.setFillColor(color)
        context.setLineWidth(17)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        func path(_ draw: (CGMutablePath) -> Void) {
            let p = CGMutablePath()
            draw(p)
            context.addPath(p)
            context.strokePath()
        }
        func head(_ tip: CGPoint, _ a: CGPoint, _ b: CGPoint) {
            context.beginPath()
            context.move(to: tip)
            context.addLine(to: a)
            context.addLine(to: b)
            context.closePath()
            context.fillPath()
        }
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

        let left = kind == .left || kind == .slightLeft || kind == .sharpLeft || kind == .exitLeft
        let right = kind == .right || kind == .slightRight || kind == .sharpRight || kind == .exitRight
        if right {
            context.translateBy(x: 160, y: 0)
            context.scaleBy(x: -1, y: 1)
        }
        if left || right {
            if kind == .slightLeft || kind == .slightRight || kind == .exitLeft || kind == .exitRight {
                path {
                    $0.move(to: pt(108, 141))
                    $0.addLine(to: pt(108, 107))
                    $0.addQuadCurve(to: pt(55, 50), control: pt(108, 86))
                }
                head(pt(35, 28), pt(83, 37), pt(42, 78))
            } else if kind == .sharpLeft || kind == .sharpRight {
                path {
                    $0.move(to: pt(113, 141))
                    $0.addLine(to: pt(113, 48))
                    $0.addLine(to: pt(52, 104))
                }
                head(pt(27, 126), pt(43, 74), pt(81, 116))
            } else {
                path {
                    $0.move(to: pt(112, 140))
                    $0.addLine(to: pt(112, 88))
                    $0.addQuadCurve(to: pt(91, 68), control: pt(112, 68))
                    $0.addLine(to: pt(42, 68))
                }
                head(pt(17, 68), pt(54, 36), pt(54, 100))
            }
        } else {
            switch kind {
            case .straight:
                path { $0.move(to: pt(80, 139)); $0.addLine(to: pt(80, 45)) }
                head(pt(80, 14), pt(45, 58), pt(115, 58))
            case .uTurn:
                path {
                    $0.move(to: pt(113, 139))
                    $0.addLine(to: pt(113, 56))
                    $0.addQuadCurve(to: pt(48, 56), control: pt(80, 4))
                    $0.addLine(to: pt(48, 101))
                }
                head(pt(48, 133), pt(16, 93), pt(80, 93))
            case .roundabout:
                // Three counterclockwise arrows follow the ring without indicating an exit.
                for index in 0..<3 {
                    let start = -Double.pi / 2 - Double(index) * 2 * .pi / 3
                    let end = start - 1.32
                    func ringPoint(_ angle: Double) -> CGPoint {
                        pt(80 + 48 * CGFloat(cos(angle)), 80 + 48 * CGFloat(sin(angle)))
                    }
                    path { ring in
                        ring.move(to: ringPoint(start))
                        for segment in 1...16 {
                            ring.addLine(to: ringPoint(start + (end - start) * Double(segment) / 16))
                        }
                    }
                    let tip = ringPoint(end - 0.35)
                    let center = ringPoint(end + 0.05)
                    let radial = pt(CGFloat(cos(end)), CGFloat(sin(end)))
                    head(tip, pt(center.x + radial.x * 17, center.y + radial.y * 17),
                         pt(center.x - radial.x * 17, center.y - radial.y * 17))
                }
            case .arrive:
                path { $0.move(to: pt(51, 141)); $0.addLine(to: pt(51, 24)) }
                context.beginPath()
                context.move(to: pt(57, 28))
                context.addQuadCurve(to: pt(102, 27), control: pt(78, 17))
                context.addQuadCurve(to: pt(138, 28), control: pt(122, 37))
                context.addLine(to: pt(138, 83))
                context.addQuadCurve(to: pt(98, 82), control: pt(120, 91))
                context.addQuadCurve(to: pt(57, 83), control: pt(77, 71))
                context.closePath()
                context.fillPath()
            default:
                if warning {
                    path {
                        $0.move(to: pt(80, 30))
                        $0.addLine(to: pt(80, 97))
                    }
                    context.fillEllipse(in: CGRect(x: 70, y: 120, width: 20, height: 20))
                    return
                }
                path {
                    $0.move(to: pt(80, 108))
                    $0.addLine(to: pt(80, 96))
                    $0.addQuadCurve(to: pt(104, 67), control: pt(80, 88))
                    $0.addCurve(to: pt(49, 61), control1: pt(137, 30), control2: pt(55, 12))
                }
                context.fillEllipse(in: CGRect(x: 70, y: 124, width: 20, height: 20))
            }
        }
    }
}
