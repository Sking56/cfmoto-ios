import CoreGraphics
import CoreText
import Foundation
import NavManeuvers

/// Paints projected streets in the map area of the dashboard's top-left coordinate space.
enum RoadPainter {
    // Interior stroke colors in minor, local, major order.
    static var darkVectorRoadColors: [(Int, Int, Int)] {
        [(40, 53, 62), (62, 79, 89), (142, 116, 76)]
    }

    private struct Palette {
        let casing: CGColor
        let majorCasing: CGColor
        let labelBacking: CGColor
        let minor: CGColor
        let local: CGColor
        let major: CGColor
        let text: CGColor
        let halo: CGColor

        init(_ theme: CardTheme, vector: Bool = false) {
            func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
                CGColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1)
            }
            if vector {
                switch theme {
                case .dark:
                    casing = rgb(24, 32, 38)
                    majorCasing = rgb(57, 46, 32)
                    labelBacking = CGColor(red: 23 / 255.0, green: 32 / 255.0, blue: 39 / 255.0, alpha: 0.88)
                    let fills = RoadPainter.darkVectorRoadColors
                    func fill(_ index: Int) -> CGColor {
                        let (r, g, b) = fills[index]
                        return rgb(CGFloat(r), CGFloat(g), CGFloat(b))
                    }
                    minor = fill(0)
                    local = fill(1)
                    major = fill(2)
                    text = rgb(225, 234, 237)
                    halo = rgb(23, 32, 39)
                case .daylight:
                    casing = rgb(176, 192, 188)
                    majorCasing = rgb(193, 161, 105)
                    labelBacking = CGColor(red: 246 / 255.0, green: 249 / 255.0, blue: 244 / 255.0, alpha: 0.88)
                    minor = rgb(235, 242, 238)
                    local = rgb(252, 252, 247)
                    major = rgb(255, 222, 153)
                    text = rgb(32, 53, 61)
                    halo = rgb(247, 250, 246)
                }
                return
            }
            switch theme {
            case .dark:
                casing = rgb(20, 29, 34)
                majorCasing = rgb(31, 42, 47)
                labelBacking = rgb(25, 36, 42)
                minor = rgb(43, 57, 64)
                local = rgb(54, 71, 79)
                major = rgb(75, 91, 96)
                text = rgb(190, 207, 213)
                halo = rgb(25, 36, 42)
            case .daylight:
                casing = rgb(186, 205, 203)
                majorCasing = rgb(190, 177, 143)
                labelBacking = rgb(239, 246, 243)
                minor = rgb(234, 242, 240)
                local = rgb(247, 250, 247)
                major = rgb(255, 250, 229)
                text = rgb(43, 67, 74)
                halo = rgb(239, 246, 243)
            }
        }

        func fill(_ kind: RoadKind) -> CGColor {
            switch kind {
            case .minor: minor
            case .local: local
            case .major: major
            }
        }
    }

    private static func width(_ kind: RoadKind, vector: Bool) -> CGFloat {
        if vector {
            switch kind {
            case .minor: return 1.25
            case .local: return 3.25
            case .major: return 7
            }
        }
        return switch kind {
        case .minor: 1.5
        case .local: 3
        case .major: 6
        }
    }

    private static func valid(_ p: CGPoint) -> Bool {
        p.x.isFinite && p.y.isFinite && abs(p.x) < 1_000_000 && abs(p.y) < 1_000_000
    }

    // Invalid samples split streets rather than connecting across missing data.
    private static func runs(_ points: [CGPoint]) -> [[CGPoint]] {
        var result: [[CGPoint]] = []
        var run: [CGPoint] = []
        for p in points {
            if valid(p) {
                if run.last != p { run.append(p) }
            } else {
                if run.count >= 2 { result.append(run) }
                run = []
            }
        }
        if run.count >= 2 { result.append(run) }
        return result
    }

    private struct Vertex: Hashable {
        let x: CGFloat
        let y: CGFloat

        init(_ p: CGPoint) {
            x = p.x
            y = p.y
        }
    }

    private static func junctions(_ roads: [ProjectedRoad]) -> Set<Vertex> {
        var seen = Set<Vertex>()
        var shared = Set<Vertex>()
        for road in roads {
            for p in road.points where valid(p) {
                let vertex = Vertex(p)
                if !seen.insert(vertex).inserted { shared.insert(vertex) }
            }
        }
        return shared
    }

    private static func path(_ points: [CGPoint], junctions: Set<Vertex>) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first, let last = points.last else { return path }
        path.move(to: first)
        if points.count > 2 {
            for i in 1..<(points.count - 1) {
                let a = points[i - 1], b = points[i], c = points[i + 1]
                let incoming = hypot(b.x - a.x, b.y - a.y)
                let outgoing = hypot(c.x - b.x, c.y - b.y)
                guard incoming > 0, outgoing > 0, !junctions.contains(Vertex(b)) else {
                    path.addLine(to: b)
                    continue
                }
                let ux = (b.x - a.x) / incoming, uy = (b.y - a.y) / incoming
                let vx = (c.x - b.x) / outgoing, vy = (c.y - b.y) / outgoing
                let dot = ux * vx + uy * vy
                // Keep sharp turns and shared intersections exactly on their source vertices.
                guard dot > 0.5, dot < 0.9999 else {
                    path.addLine(to: b)
                    continue
                }
                let radius = min(4, incoming / 2, outgoing / 2)
                let entry = CGPoint(x: b.x - ux * radius, y: b.y - uy * radius)
                let exit = CGPoint(x: b.x + vx * radius, y: b.y + vy * radius)
                path.addLine(to: entry)
                path.addQuadCurve(to: exit, control: b)
            }
        }
        path.addLine(to: last)
        return path
    }

    // Fixed map-space attribution bounds, also reserved during label placement.
    private static let attributionBounds = CGRect(x: 460, y: 320, width: 332, height: 20)

    static func drawAreas(_ areas: [ProjectedArea], in context: CGContext, theme: CardTheme, fullScreen: Bool = false) {
        guard areas.count <= 500 else { return }
        func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
            CGColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1)
        }
        let dark = theme == .dark
        let colors: [AreaKind: CGColor] = [
            .building: dark ? color(46, 57, 66) : color(208, 217, 212),
            .water: dark ? color(22, 54, 76) : color(163, 208, 232),
            .park: dark ? color(29, 57, 46) : color(190, 222, 182)
        ]
        context.saveGState()
        defer { context.restoreGState() }
        if !fullScreen { context.clip(to: CGRect(x: 0, y: 84, width: 800, height: 258)) }
        var vertices = 0
        // Water and parks form the background, buildings sit above them.
        for kind in [AreaKind.water, .park, .building] {
            guard let fill = colors[kind] else { continue }
            context.setFillColor(fill)
            for area in areas where area.kind == kind {
                let count = area.rings.reduce(0) { $0 + $1.count }
                guard count <= 12_000 - vertices else { return }
                vertices += count
                let path = CGMutablePath()
                for ring in area.rings {
                    guard ring.count >= 3, ring.allSatisfy(valid) else { continue }
                    path.addLines(between: ring)
                    path.closeSubpath()
                }
                context.addPath(path)
                context.drawPath(using: .eoFill)
            }
        }
    }

    static func drawAttribution(in context: CGContext, theme: CardTheme) {
        context.saveGState()
        defer { context.restoreGState() }
        let dark = theme == .dark
        context.setFillColor(dark ? CGColor(gray: 0.10, alpha: 1) : CGColor(gray: 0.97, alpha: 1))
        context.addPath(CGPath(roundedRect: attributionBounds, cornerWidth: 4, cornerHeight: 4, transform: nil))
        context.fillPath()
        let font = CTFontCreateWithName("HelveticaNeue-Medium" as CFString, 12, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: dark ? 0.92 : 0.14, alpha: 1)
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "OpenFreeMap © OpenMapTiles Data from OpenStreetMap", attributes: attributes))
        context.translateBy(x: attributionBounds.minX + 6, y: attributionBounds.maxY - 4)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.textPosition = .zero
        CTLineDraw(line, context)
    }

    static func draw(_ roads: [ProjectedRoad], in context: CGContext, theme: CardTheme, frame: GeometryFrame) {
        let vector = frame.vectorAttribution
        let palette = Palette(theme, vector: vector)
        let shared = junctions(roads)
        let streets = roads.map { (road: $0, runs: runs($0.points)) }
        context.saveGState()
        defer { context.restoreGState() }
        if !frame.mapOnly { context.clip(to: CGRect(x: 0, y: 84, width: 800, height: 258)) }
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for kind in [RoadKind.minor, .local, .major] {
            let paths = streets.filter { $0.road.kind == kind }.flatMap { $0.runs.map { path($0, junctions: shared) } }
            for casing in [true, false] {
                context.setStrokeColor(casing ? (kind == .major ? palette.majorCasing : palette.casing) : palette.fill(kind))
                context.setLineWidth(width(kind, vector: vector) + (casing ? (vector && kind == .major ? 3 : 2) : 0))
                for path in paths {
                    context.addPath(path)
                    context.strokePath()
                }
            }
        }

        var occupied = [
            CGRect(x: 373, y: 232, width: 54, height: 49),
            CGRect(x: 738, y: 92, width: 52, height: 56),
            CGRect(x: 18, y: 298, width: 120, height: 33)
        ]
        if frame.mapOnly {
            occupied = [occupied[0], CGRect(x: 8, y: 8, width: 148, height: 68),
                        CGRect(x: 734, y: 8, width: 60, height: 60),
                        CGRect(x: 8, y: 338, width: 120, height: 60)]
        }
        if frame.vectorAttribution {
            occupied.append(attributionBounds.offsetBy(dx: 0, dy: frame.mapOnly ? 52 : 0).insetBy(dx: -3, dy: -3))
        }
        let labelBounds = frame.mapOnly ? CGRect(x: 3, y: 3, width: 794, height: 394)
                                        : CGRect(x: 3, y: 87, width: 794, height: 252)
        if let turn = frame.turn, valid(turn) {
            occupied.append(CGRect(x: turn.x - 13, y: turn.y - 13, width: 26, height: 26))
        }
        // Bound collision work even when a caller supplies unusually large route geometry.
        guard frame.history.count <= 2048, frame.ahead.count <= 2048 else { return }
        let protected = runs(frame.history) + runs(frame.ahead)
        var examined = 0
        var placedNames = Set<String>()
        // Vector tiles often split roads into short pieces. Favor longer visible
        // pieces near the vehicle before spending the label budget.
        let labelStreets = vector
            ? rankedVectorStreets(streets.map { $0.road }).map { (road: $0, runs: runs($0.points)) }
            : streets
        for kind in [RoadKind.major, .local, .minor] {
            for street in labelStreets.prefix(100) where street.road.kind == kind {
                guard examined < 100, placedNames.count < (vector ? 12 : 16) else { return }
                if vector && kind == .minor { continue }
                guard let raw = street.road.name else { continue }
                examined += 1
                // Skip oversized names and geometry before trimming, shaping or sampling.
                guard raw.utf8.prefix(193).count <= 192, street.road.points.count <= 256 else { continue }
                let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, name.count <= 48,
                      !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { continue }
                let key = name.lowercased()
                guard !placedNames.contains(key) else { continue }
                let font = CTFontCreateWithName(
                    (vector && kind == .major ? "HelveticaNeue-Bold" : "HelveticaNeue-Medium") as CFString,
                    kind == .major ? 15 : 13, nil)
                let attributes: [NSAttributedString.Key: Any] = [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): palette.text
                ]
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: name, attributes: attributes))
                var ascent: CGFloat = 0
                var descent: CGFloat = 0
                let length = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
                guard length > 0, length <= 180 else { continue }
                var placed = false
                for run in street.runs where !placed {
                    for fraction in [0.5, 0.3, 0.7] {
                        guard let (center, angle) = labelPosition(run, fraction: fraction, span: length + 14),
                              !vector || abs(angle) <= .pi * 0.28 else { continue }
                        let transform = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle)
                        let local = CGRect(x: -length / 2 - 4, y: -(ascent + descent) / 2 - 3,
                                           width: length + 8, height: ascent + descent + 6)
                        let bounds = local.applying(transform).integral
                        guard labelBounds.contains(bounds),
                              !occupied.contains(where: { $0.intersects(bounds) }),
                              !protected.contains(where: { intersects($0, rect: bounds.insetBy(dx: -9, dy: -9)) }) else { continue }
                        context.saveGState()
                        context.concatenate(transform)
                        if vector {
                            // A restrained backing keeps glyphs legible over water,
                            // buildings and intersecting roads at dashboard resolution.
                            let backing = local.insetBy(dx: -1, dy: -1)
                            context.setFillColor(palette.labelBacking)
                            context.addPath(CGPath(roundedRect: backing, cornerWidth: 3, cornerHeight: 3, transform: nil))
                            context.fillPath()
                        }
                        // Core Text uses a bottom-left baseline.
                        context.scaleBy(x: 1, y: -1)
                        context.textMatrix = .identity
                        context.textPosition = CGPoint(x: -length / 2, y: (descent - ascent) / 2)
                        context.setTextDrawingMode(.stroke)
                        context.setStrokeColor(palette.halo)
                        context.setLineWidth(3)
                        context.setLineJoin(.round)
                        CTLineDraw(line, context)
                        context.setTextDrawingMode(.fill)
                        context.textPosition = CGPoint(x: -length / 2, y: (descent - ascent) / 2)
                        CTLineDraw(line, context)
                        context.restoreGState()
                        occupied.append(bounds.insetBy(dx: -4, dy: -4))
                        placedNames.insert(key)
                        placed = true
                        break
                    }
                }
            }
        }
    }

    /// Bound ranking work to the renderer's visible-segment budget. Stable
    /// ordering keeps labels from jumping when equally sized roads compete.
    private static func rankedVectorStreets(_ roads: [ProjectedRoad]) -> [ProjectedRoad] {
        var ranked: [(road: ProjectedRoad, score: CGFloat, index: Int)] = []
        for (index, road) in roads.prefix(2_000).enumerated() {
            guard road.kind != .minor, road.name != nil,
                  (2...256).contains(road.points.count) else { continue }
            var length: CGFloat = 0
            for i in 1..<road.points.count {
                let a = road.points[i - 1], b = road.points[i]
                guard valid(a), valid(b) else { length = 0; break }
                length += hypot(b.x - a.x, b.y - a.y)
            }
            guard length >= 36, let first = road.points.first, let last = road.points.last else { continue }
            let distance = hypot((first.x + last.x) / 2 - 400, (first.y + last.y) / 2 - 220)
            ranked.append((road, min(length, 500) - distance * 0.15, index))
        }
        ranked.sort {
            if $0.road.kind != $1.road.kind { return $0.road.kind == .major }
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.index < $1.index
        }
        return ranked.prefix(100).map { $0.road }
    }

    private static func labelPosition(_ points: [CGPoint], fraction: CGFloat, span: CGFloat) -> (CGPoint, CGFloat)? {
        var distances: [CGFloat] = [0]
        for i in 1..<points.count {
            distances.append(distances[i - 1] + hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y))
        }
        guard let total = distances.last, total >= span else { return nil }
        let position = total * fraction
        guard position >= span / 2, position + span / 2 <= total else { return nil }
        func sample(_ d: CGFloat) -> CGPoint {
            for i in 1..<points.count where distances[i] >= d && distances[i] > distances[i - 1] {
                let t = (d - distances[i - 1]) / (distances[i] - distances[i - 1])
                return CGPoint(x: points[i - 1].x + t * (points[i].x - points[i - 1].x),
                               y: points[i - 1].y + t * (points[i].y - points[i - 1].y))
            }
            return points[points.count - 1]
        }
        let a = sample(position - span / 2)
        let b = sample(position + span / 2)
        let center = sample(position)
        let chord = hypot(b.x - a.x, b.y - a.y)
        // Avoid labeling tight bends where a straight baseline would leave the street.
        guard chord >= span * 0.94,
              hypot(center.x - (a.x + b.x) / 2, center.y - (a.y + b.y) / 2) <= 5 else { return nil }
        var angle = atan2(b.y - a.y, b.x - a.x)
        if angle > .pi / 2 { angle -= .pi }
        if angle < -.pi / 2 { angle += .pi }
        guard abs(angle) <= .pi * 0.36 else { return nil }
        return (center, angle)
    }

    private static func intersects(_ points: [CGPoint], rect: CGRect) -> Bool {
        for i in 1..<points.count {
            let a = points[i - 1], b = points[i]
            var lo: CGFloat = 0
            var hi: CGFloat = 1
            let dx = b.x - a.x, dy = b.y - a.y
            let p = [-dx, dx, -dy, dy]
            let q = [a.x - rect.minX, rect.maxX - a.x, a.y - rect.minY, rect.maxY - a.y]
            for j in 0..<4 {
                if p[j] == 0 {
                    if q[j] < 0 { hi = -1; break }
                } else {
                    let t = q[j] / p[j]
                    if p[j] < 0 { lo = max(lo, t) } else { hi = min(hi, t) }
                }
            }
            if lo <= hi { return true }
        }
        return false
    }
}
