import CoreGraphics
import CoreText
import Foundation
import NavManeuvers

public struct GeometryRenderer: Sendable {
    /// Dark vector road interior RGB values in minor, local, major order.
    public static var darkVectorRoadColors: [(Int, Int, Int)] { RoadPainter.darkVectorRoadColors }

    public init() {}

    public func render(_ frame: GeometryFrame, theme: CardTheme, units: RideUnits) throws -> CGImage {
        try render(frame, theme: theme, units: units, notice: .none)
    }

    /// Draws navigation and the current reroute notice in a single artwork pass.
    public func render(_ frame: GeometryFrame, theme: CardTheme, units: RideUnits, notice: RerouteNotice) throws -> CGImage {
        if frame.mapOnly { return try renderFreeDrive(frame, theme: theme, units: units) }
        let status = frame.card.progress.status
        // Uncertain positions and arrival retain the full dedicated status screen.
        guard status == .tracking || status == .offRoute || status == .wrongWay else {
            return try ManeuverRenderer().render(frame.card, theme: theme, units: units)
        }
        guard let context = CGContext(data: nil, width: 800, height: 400, bitsPerComponent: 8,
                                      bytesPerRow: 3200, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ManeuverRenderer.RenderError.drawingContext
        }
        let colors = GeometryColors(theme)
        let canvas = GeometryCanvas(context: context)
        context.translateBy(x: 0, y: 400)
        context.scaleBy(x: 1, y: -1)
        canvas.fill(CGRect(x: 0, y: 0, width: 800, height: 400), colors.map)

        context.saveGState()
        context.clip(to: CGRect(x: 0, y: 84, width: 800, height: 258))
        RoadPainter.drawAreas(frame.areas, in: context, theme: theme)
        if frame.roads.isEmpty && frame.areas.isEmpty {
            canvas.grid(heading: frame.heading, colors: colors)
        } else {
            RoadPainter.draw(frame.roads, in: context, theme: theme, frame: frame)
        }
        canvas.route(frame.history, width: 7, color: colors.history)
        canvas.route(frame.ahead, width: 15, color: colors.glow)
        canvas.route(frame.ahead, width: 11, color: colors.casing)
        canvas.route(frame.ahead, width: 6, color: colors.mint)
        canvas.route(frame.ahead, width: 2, color: colors.highlight)
        if let turn = frame.turn, canvas.valid(turn) {
            canvas.circle(turn, radius: 9, color: colors.casing)
            canvas.circle(turn, radius: 6, color: colors.mint)
            canvas.circle(turn, radius: 2.5, color: colors.map)
        }
        canvas.vehicle(colors)
        canvas.compass(heading: frame.heading, colors: colors)
        if frame.vectorAttribution {
            RoadPainter.drawAttribution(in: context, theme: theme)
        }
        if frame.metersPerPixel.isFinite && frame.metersPerPixel > 0 {
            let meters = frame.metersPerPixel * 72
            let scale = geometryDistance(meters, units: units)
            canvas.line([CGPoint(x: 24, y: 321), CGPoint(x: 24, y: 326),
                         CGPoint(x: 96, y: 326), CGPoint(x: 96, y: 321)], width: 2, color: colors.secondary)
            canvas.text(scale, x: 24, y: 316, size: 12, color: colors.secondary, bold: true)
        }
        context.restoreGState()

        canvas.fill(CGRect(x: 0, y: 0, width: 800, height: 84), colors.panel)
        canvas.fill(CGRect(x: 0, y: 82, width: 800, height: 2), colors.mint)
        canvas.round(CGRect(x: 12, y: 7, width: 72, height: 70), radius: 17, color: colors.badge)
        let tracking = status == .tracking
        // The primary icon has more visual weight than the secondary information.
        context.saveGState()
        context.translateBy(x: 46, y: 42)
        context.scaleBy(x: 1.18, y: 1.18)
        context.translateBy(x: -46, y: -42)
        canvas.arrow(tracking ? frame.card.maneuver.kind : .unknown,
                     color: tracking ? colors.mint : colors.secondary)
        context.restoreGState()
        if tracking {
            let distance = frame.card.progress.formattedDistanceToTurn(units: units) ?? "—"
            canvas.text("IN", x: 98, y: 25, size: 12, color: colors.secondary, bold: true)
            canvas.text(distance, x: 96, y: 62, size: 36, color: colors.primary, bold: true, width: 218)
            let road = frame.card.maneuver.road?.trimmingCharacters(in: .whitespacesAndNewlines)
            let street = road.flatMap { $0.isEmpty ? nil : $0 } ?? frame.card.maneuver.instruction
            let following = usefulFollowing(frame, notice: notice)
            canvas.text(notice.label ?? geometryLabel(frame.card.maneuver.kind), x: 336, y: 25,
                        size: 12, color: colors.mint, bold: true, width: 250)
            canvas.text(street, x: 336, y: 57, size: 25, color: colors.primary, bold: true,
                        width: following == nil ? 446 : 260, truncate: true)
            if let (maneuver, gap) = following {
                canvas.fill(CGRect(x: 608, y: 13, width: 1, height: 58), colors.divider)
                canvas.text("THEN · \(geometryDistance(gap, units: units))", x: 622, y: 26,
                            size: 12, color: colors.secondary, bold: true, width: 164, truncate: true)
                canvas.text(geometryLabel(maneuver.kind), x: 622, y: 54, size: 19,
                            color: colors.primary, bold: true, width: 164, truncate: true)
            }
        } else {
            let warning = frame.approachingStart ? "Join route" : (status == .wrongWay ? "Wrong way" : "Off route")
            canvas.text(warning, x: 98, y: 54, size: 32, color: colors.primary, bold: true, width: 224)
            canvas.text(notice.label ?? "NAVIGATION", x: 336, y: 25, size: 12,
                        color: colors.mint, bold: true, width: 440)
            let detail = frame.approachingStart ? "Head toward the route" :
                (status == .wrongWay ? "Check your direction" : "Check the planned route")
            canvas.text(detail, x: 336, y: 57, size: 25, color: colors.primary, bold: true,
                        width: 446, truncate: true)
        }
        canvas.fill(CGRect(x: 320, y: 13, width: 1, height: 58), colors.divider)

        canvas.fill(CGRect(x: 0, y: 342, width: 800, height: 58), colors.panel)
        canvas.fill(CGRect(x: 0, y: 342, width: 800, height: 1), colors.divider)
        let speed: String
        if let value = frame.card.progress.speed, value.isFinite, value >= 0 {
            let converted = min(value, 1000) * (units == .metric ? 3.6 : 2.236936)
            speed = "\(Int(converted.rounded())) \(units == .metric ? "km/h" : "mph")"
        } else {
            speed = "—"
        }
        let eta: String
        if tracking && frame.card.arrival.timeIntervalSinceReferenceDate.isFinite {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "HH:mm"
            eta = formatter.string(from: frame.card.arrival)
        } else {
            eta = "—"
        }
        let values = [("SPEED", speed), ("ETA", eta),
                      ("REMAINING", tracking ? geometryDistance(frame.card.progress.remaining, units: units) : "—")]
        for (index, item) in values.enumerated() {
            let x = CGFloat(index) * (800 / 3) + 22
            if index > 0 {
                canvas.fill(CGRect(x: x - 22, y: 354, width: 1, height: 34), colors.divider)
            }
            canvas.text(item.0, x: x, y: 359, size: 10, color: colors.secondary, bold: true)
            canvas.text(item.1, x: x, y: 384, size: 22, color: colors.primary, bold: true, width: 230)
        }
        guard let image = context.makeImage() else { throw ManeuverRenderer.RenderError.imageCreation }
        return image
    }

    /// Map-only artwork has no maneuver, route line, ETA or arrival panel.
    private func renderFreeDrive(_ frame: GeometryFrame, theme: CardTheme, units: RideUnits) throws -> CGImage {
        guard let context = CGContext(data: nil, width: 800, height: 400, bitsPerComponent: 8,
                                      bytesPerRow: 3200, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ManeuverRenderer.RenderError.drawingContext
        }
        context.translateBy(x: 0, y: 400)
        context.scaleBy(x: 1, y: -1)
        let canvas = GeometryCanvas(context: context)
        let colors = GeometryColors(theme)
        let located = frame.card.progress.status == .tracking
        canvas.fill(CGRect(x: 0, y: 0, width: 800, height: 400), colors.map)
        guard located else {
            canvas.text("Waiting for GPS", x: 278, y: 210, size: 32, color: colors.primary, bold: true)
            guard let image = context.makeImage() else { throw ManeuverRenderer.RenderError.imageCreation }
            return image
        }
        RoadPainter.drawAreas(frame.areas, in: context, theme: theme, fullScreen: true)
        RoadPainter.draw(frame.roads, in: context, theme: theme, frame: frame)
        canvas.vehicle(colors)
        context.saveGState()
        context.translateBy(x: 0, y: -82)
        canvas.compass(heading: frame.heading, colors: colors)
        context.restoreGState()
        if frame.vectorAttribution {
            context.saveGState()
            context.translateBy(x: 0, y: 52)
            RoadPainter.drawAttribution(in: context, theme: theme)
            context.restoreGState()
        }
        if frame.roads.isEmpty && frame.areas.isEmpty {
            canvas.text("Map detail unavailable", x: 257, y: 155, size: 26, color: colors.primary, bold: true)
        }
        let speed = frame.card.progress.speed.flatMap { value -> String? in
            guard value.isFinite, (0...70).contains(value) else { return nil }
            return String(Int((value * (units == .metric ? 3.6 : 2.236936)).rounded()))
        } ?? "—"
        canvas.round(CGRect(x: 14, y: 14, width: 134, height: 54), radius: 14, color: colors.panel)
        canvas.text(speed, x: 28, y: 54, size: 36, color: colors.primary, bold: true, width: 61)
        canvas.text(units == .metric ? "km/h" : "mph", x: 94, y: 51, size: 16, color: colors.mint, bold: true)
        if frame.metersPerPixel.isFinite && frame.metersPerPixel > 0 {
            canvas.round(CGRect(x: 14, y: 346, width: 100, height: 42), radius: 10, color: colors.panel)
            canvas.text(geometryDistance(frame.metersPerPixel * 72, units: units), x: 28, y: 366,
                        size: 14, color: colors.primary, bold: true, width: 76)
            canvas.line([CGPoint(x: 28, y: 372), CGPoint(x: 28, y: 377),
                         CGPoint(x: 100, y: 377), CGPoint(x: 100, y: 372)], width: 2, color: colors.secondary)
        }
        guard let image = context.makeImage() else { throw ManeuverRenderer.RenderError.imageCreation }
        return image
    }
}

/// Show a second action only when it is close enough to prepare for now.
private func usefulFollowing(_ frame: GeometryFrame, notice: RerouteNotice) -> (Maneuver, Double)? {
    let progress = frame.card.progress
    let speed = progress.speed.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } ?? 0
    let proximity = min(500, max(250, speed * 12))
    let currentKind = frame.card.maneuver.kind
    guard progress.status == .tracking, notice == .none,
          currentKind != .straight, currentKind != .unknown, currentKind != .arrive,
          progress.distanceToTurn.isFinite, progress.distanceToTurn >= 0,
          progress.distanceToTurn <= proximity,
          let maneuver = frame.followingManeuver, let gap = frame.followingDistance,
          gap.isFinite, gap > 0, gap <= 150,
          maneuver.kind != .unknown, maneuver.kind != .straight else { return nil }
    return (maneuver, gap)
}

private extension RerouteNotice {
    var label: String? {
        switch self {
        case .none: nil
        case .calculating: "REROUTING"
        case .unavailable: "ROUTE UNAVAILABLE"
        case .restored: "ROUTE RESTORED"
        }
    }
}

private func geometryDistance(_ meters: Double, units: RideUnits) -> String {
    guard meters.isFinite, meters >= 0 else { return "—" }
    let m = min(meters, 1_000_000_000)
    switch units {
    case .metric:
        return m >= 1000 ? String(format: "%.1f km", m / 1000) : "\(Int(m.rounded())) m"
    case .imperial:
        return m >= 402.336 ? String(format: "%.1f mi", m / 1609.344) : "\(Int((m * 3.28084).rounded())) ft"
    }
}

private func geometryLabel(_ kind: TurnKind) -> String {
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

private struct GeometryColors {
    let map, panel, primary, secondary, divider, grid, history: CGColor
    let mint, highlight, casing, glow, badge: CGColor

    init(_ theme: CardTheme) {
        func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
            CGColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a)
        }
        switch theme {
        case .dark:
            map = rgb(19, 27, 32); panel = rgb(12, 22, 28)
            primary = rgb(247, 252, 253); secondary = rgb(151, 174, 182)
            divider = rgb(44, 63, 71); grid = rgb(42, 57, 64)
            history = rgb(70, 91, 99); mint = rgb(65, 231, 190)
            highlight = rgb(171, 255, 227); casing = rgb(11, 77, 69)
            glow = rgb(46, 220, 175, 0.17); badge = rgb(22, 56, 53)
        case .daylight:
            map = rgb(225, 234, 233); panel = rgb(249, 252, 251)
            primary = rgb(16, 37, 42); secondary = rgb(66, 91, 98)
            divider = rgb(192, 210, 209); grid = rgb(202, 217, 215)
            history = rgb(133, 157, 158); mint = rgb(0, 116, 93)
            highlight = rgb(41, 177, 142); casing = rgb(247, 255, 251)
            glow = rgb(0, 133, 103, 0.17); badge = rgb(218, 240, 232)
        }
    }
}

private struct GeometryCanvas {
    let context: CGContext

    func valid(_ p: CGPoint) -> Bool { p.x.isFinite && p.y.isFinite && abs(p.x) < 1e7 && abs(p.y) < 1e7 }

    func fill(_ rect: CGRect, _ color: CGColor) {
        context.setFillColor(color)
        context.fill(rect)
    }

    func round(_ rect: CGRect, radius: CGFloat, color: CGColor) {
        context.setFillColor(color)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
    }

    func circle(_ p: CGPoint, radius: CGFloat, color: CGColor) {
        context.setFillColor(color)
        context.fillEllipse(in: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
    }

    func line(_ points: [CGPoint], width: CGFloat, color: CGColor) {
        guard let first = points.first, valid(first) else { return }
        context.setStrokeColor(color)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.beginPath()
        context.move(to: first)
        for point in points.dropFirst() {
            if valid(point) { context.addLine(to: point) }
        }
        context.strokePath()
    }

    func route(_ points: [CGPoint], width: CGFloat, color: CGColor) {
        // Break at invalid points so malformed geometry cannot create a line across the map.
        var run: [CGPoint] = []
        for point in points {
            if valid(point) { run.append(point) }
            else { line(run, width: width, color: color); run.removeAll(keepingCapacity: true) }
        }
        if run.count > 1 { line(run, width: width, color: color) }
    }

    func grid(heading: Double, colors: GeometryColors) {
        context.saveGState()
        context.translateBy(x: 400, y: 213)
        let angle = heading.isFinite ? heading.truncatingRemainder(dividingBy: 360) : 0
        context.rotate(by: -CGFloat(angle) * .pi / 180)
        for i in -12...12 {
            let n = CGFloat(i) * 52
            line([CGPoint(x: n, y: -650), CGPoint(x: n, y: 650)], width: 1, color: colors.grid)
            line([CGPoint(x: -650, y: n), CGPoint(x: 650, y: n)], width: 1, color: colors.grid)
        }
        context.restoreGState()
    }

    func vehicle(_ colors: GeometryColors) {
        let p = CGPoint(x: 400, y: 259)
        circle(p, radius: 24, color: colors.glow)
        circle(p, radius: 18, color: colors.casing)
        context.beginPath()
        context.move(to: CGPoint(x: 400, y: 236))
        context.addLine(to: CGPoint(x: 416, y: 273))
        context.addLine(to: CGPoint(x: 400, y: 265))
        context.addLine(to: CGPoint(x: 384, y: 273))
        context.closePath()
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.setStrokeColor(colors.mint)
        context.setLineWidth(2)
        context.drawPath(using: .fillStroke)
    }

    func compass(heading: Double, colors: GeometryColors) {
        round(CGRect(x: 742, y: 96, width: 44, height: 48), radius: 12, color: colors.panel)
        text("N", x: 757, y: 133, size: 13, color: colors.secondary, bold: true)
        context.saveGState()
        context.translateBy(x: 764, y: 109)
        let angle = heading.isFinite ? heading.truncatingRemainder(dividingBy: 360) : 0
        // In heading-up coordinates north is at minus the vehicle's bearing.
        context.rotate(by: -CGFloat(angle) * .pi / 180)
        context.beginPath()
        context.move(to: CGPoint(x: 0, y: -8))
        context.addLine(to: CGPoint(x: 5, y: 6))
        context.addLine(to: CGPoint(x: 0, y: 3))
        context.addLine(to: CGPoint(x: -5, y: 6))
        context.closePath()
        context.setFillColor(colors.mint)
        context.fillPath()
        context.restoreGState()
    }

    func text(_ value: String, x: CGFloat, y: CGFloat, size: CGFloat, color: CGColor,
              bold: Bool = false, width: CGFloat = 800, truncate: Bool = false) {
        func makeLine(_ fontSize: CGFloat) -> CTLine {
            let font = CTFontCreateWithName((bold ? "HelveticaNeue-Bold" : "HelveticaNeue") as CFString, fontSize, nil)
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
            ]
            return CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: attributes))
        }
        var line = makeLine(size)
        let measured = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        if measured > width && measured > 0 {
            if truncate {
                // Use the same font and color for the ellipsis as the text.
                let font = CTFontCreateWithName((bold ? "HelveticaNeue-Bold" : "HelveticaNeue") as CFString, size, nil)
                let attrs: [NSAttributedString.Key: Any] = [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
                ]
                let ellipsis = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attrs))
                line = CTLineCreateTruncatedLine(line, Double(width), .end, ellipsis) ?? ellipsis
            } else {
                line = makeLine(size * width / measured)
            }
        }
        context.saveGState()
        context.translateBy(x: x, y: y)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.textPosition = .zero
        CTLineDraw(line, context)
        context.restoreGState()
    }

    func arrow(_ kind: TurnKind, color: CGColor) {
        context.saveGState()
        context.translateBy(x: 16, y: 12)
        defer { context.restoreGState() }
        let right = kind == .right || kind == .slightRight || kind == .sharpRight || kind == .exitRight
        if right {
            context.translateBy(x: 60, y: 0)
            context.scaleBy(x: -1, y: 1)
        }
        func head(_ tip: CGPoint, _ a: CGPoint, _ b: CGPoint) {
            context.beginPath()
            context.move(to: tip); context.addLine(to: a); context.addLine(to: b)
            context.closePath()
            context.setFillColor(color); context.fillPath()
        }
        let p: (CGFloat, CGFloat) -> CGPoint = { CGPoint(x: $0, y: $1) }
        switch kind {
        case .left, .right:
            line([p(42, 50), p(42, 29), p(36, 23), p(17, 23)], width: 6, color: color)
            head(p(6, 23), p(23, 10), p(23, 36))
        case .slightLeft, .slightRight, .exitLeft, .exitRight:
            line([p(42, 50), p(42, 34), p(23, 15)], width: 6, color: color)
            head(p(13, 8), p(34, 11), p(17, 28))
            if kind == .exitLeft || kind == .exitRight {
                line([p(49, 49), p(49, 34)], width: 2, color: color)
            }
        case .sharpLeft, .sharpRight:
            line([p(43, 50), p(43, 13), p(20, 35)], width: 6, color: color)
            head(p(10, 45), p(14, 23), p(32, 39))
        case .straight:
            line([p(30, 50), p(30, 17)], width: 6, color: color)
            head(p(30, 6), p(16, 23), p(44, 23))
        case .uTurn:
            line([p(43, 50), p(43, 20), p(36, 12), p(24, 12), p(17, 20), p(17, 37)], width: 6, color: color)
            head(p(17, 49), p(5, 32), p(29, 32))
        case .roundabout:
            // Three equally spaced arrows show circulation without selecting an exit.
            let center = p(30, 30)
            let radius: CGFloat = 17
            func ring(_ angle: CGFloat, radius r: CGFloat) -> CGPoint {
                p(center.x + r * cos(angle), center.y + r * sin(angle))
            }
            for index in 0..<3 {
                let start = -CGFloat.pi / 2 - CGFloat(index) * 2 * .pi / 3
                let end = start - 1.30
                let arc = (0...16).map { ring(start + (end - start) * CGFloat($0) / 16, radius: radius) }
                line(arc, width: 4, color: color)
                let tip = ring(end - 0.25, radius: radius)
                let base = ring(end + 0.12, radius: radius)
                let dx = cos(end) * 6
                let dy = sin(end) * 6
                head(tip, p(base.x + dx, base.y + dy), p(base.x - dx, base.y - dy))
            }
        case .arrive:
            line([p(17, 50), p(17, 10)], width: 5, color: color)
            head(p(18, 11), p(48, 15), p(18, 32))
        case .unknown:
            line([p(30, 15), p(30, 33)], width: 6, color: color)
            circle(p(30, 43), radius: 3.5, color: color)
        }
    }
}
