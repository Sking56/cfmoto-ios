import CoreGraphics
import CoreText
import CoreVideo
import Foundation

/// Synthetic NAV-0 artwork. Progress only selects a simulated maneuver.
public struct NavigationCardRenderer {
    private enum RenderError: Error {
        case pixelBuffer(CVReturn)
        case drawingContext
    }

    private let ink = CGColor(red: 0.035, green: 0.065, blue: 0.085, alpha: 1)
    private let panel = CGColor(red: 0.065, green: 0.115, blue: 0.14, alpha: 1)
    private let edge = CGColor(red: 0.12, green: 0.23, blue: 0.27, alpha: 1)
    private let teal = CGColor(red: 0.24, green: 0.92, blue: 0.81, alpha: 1)
    private let white = CGColor(gray: 0.97, alpha: 1)
    private let muted = CGColor(red: 0.60, green: 0.73, blue: 0.76, alpha: 1)

    public init() {}

    public func render(counter: UInt32, progress: Int) throws -> CVPixelBuffer {
        var result: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        let status = CVPixelBufferCreate(kCFAllocatorDefault, 800, 400, kCVPixelFormatType_32BGRA,
                                         attributes, &result)
        guard status == kCVReturnSuccess, let buffer = result else { throw RenderError.pixelBuffer(status) }
        let lock = CVPixelBufferLockBaseAddress(buffer, [])
        guard lock == kCVReturnSuccess else { throw RenderError.pixelBuffer(lock) }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw RenderError.drawingContext }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let bitmap = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let context = CGContext(data: base, width: 800, height: 400, bitsPerComponent: 8,
                                      bytesPerRow: stride, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: bitmap) else { throw RenderError.drawingContext }

        // Quartz coordinates are bottom-up. Artwork helpers accept top-left pixel positions.
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: x, y: 400 - y - h, width: w, height: h)
        }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, radius: CGFloat, color: CGColor) {
            context.setFillColor(color)
            context.addPath(CGPath(roundedRect: rect(x, y, w, h), cornerWidth: radius,
                                   cornerHeight: radius, transform: nil))
            context.fillPath()
        }
        func text(_ string: String, x: CGFloat, baseline: CGFloat, size: CGFloat, font: String,
                  color: CGColor, rightAligned: Bool = false) {
            let face = CTFontCreateWithName(font as CFString, size, nil)
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): face,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
            ]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
            let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: rightAligned ? x - width : x, y: 400 - baseline)
            CTLineDraw(line, context)
        }
        func polygon(_ points: [CGPoint], color: CGColor) {
            guard let first = points.first else { return }
            context.beginPath()
            context.move(to: CGPoint(x: first.x, y: 400 - first.y))
            for point in points.dropFirst() {
                context.addLine(to: CGPoint(x: point.x, y: 400 - point.y))
            }
            context.closePath()
            context.setFillColor(color)
            context.fillPath()
        }

        context.setFillColor(ink)
        context.fill(CGRect(x: 0, y: 0, width: 800, height: 400))
        box(24, 16, 5, 30, radius: 2, color: teal)
        text("NAV / SIMULATION", x: 40, baseline: 39, size: 21, font: "HelveticaNeue-Bold", color: teal)
        text("RENDER  \(counter)", x: 776, baseline: 39, size: 20, font: "Menlo-Bold",
             color: white, rightAligned: true)
        box(24, 58, 752, 276, radius: 22, color: edge)
        box(26, 60, 748, 272, radius: 20, color: panel)
        box(288, 84, 2, 224, radius: 1, color: edge)

        // A filled road arrow with a wide shaft and a distinct head survives video compression.
        let turn = (max(0, progress) / 120) % 3
        let arrow: [CGPoint]
        switch turn {
        case 0:
            arrow = [(184, 286), (222, 286), (222, 180), (130, 180), (130, 147),
                     (62, 199), (130, 251), (130, 218), (184, 218)].map { CGPoint(x: CGFloat($0.0), y: CGFloat($0.1)) }
        case 1:
            arrow = [(116, 286), (78, 286), (78, 180), (170, 180), (170, 147),
                     (238, 199), (170, 251), (170, 218), (116, 218)].map { CGPoint(x: CGFloat($0.0), y: CGFloat($0.1)) }
        default:
            arrow = [(130, 286), (170, 286), (170, 185), (205, 185), (150, 116),
                     (95, 185), (130, 185)].map { CGPoint(x: CGFloat($0.0), y: CGFloat($0.1)) }
        }
        polygon(arrow, color: teal)
        let distance = ["120 m", "80 m", "40 m"][turn]
        let street = ["Demo Avenue", "Sample Road", "Practice Way"][turn]
        let maneuver = ["TURN LEFT", "TURN RIGHT", "CONTINUE"][turn]
        text(maneuver, x: 320, baseline: 111, size: 19, font: "HelveticaNeue-Bold", color: teal)
        text(distance, x: 316, baseline: 214, size: 78, font: "HelveticaNeue-Bold", color: white)
        box(320, 236, 420, 2, radius: 1, color: edge)
        text(street, x: 320, baseline: 286, size: 32, font: "HelveticaNeue-Bold", color: white)
        text("SIMULATED TURN", x: 40, baseline: 350, size: 11, font: "HelveticaNeue-Bold", color: muted)

        // Write the strip in memory row order after drawing. Each cell is opaque BGRA.
        // Four sync bits, 32 counter bits, then the XOR of the eight counter nibbles.
        context.flush()
        var checksum: UInt32 = 0
        for nibble in 0..<8 { checksum ^= (counter >> (nibble * 4)) & 0xF }
        for cell in 0..<40 {
            let bit: UInt32
            if cell < 4 {
                bit = (0b1010 >> (3 - cell)) & 1
            } else if cell < 36 {
                bit = (counter >> (35 - cell)) & 1
            } else {
                bit = (checksum >> (39 - cell)) & 1
            }
            let value: UInt8 = bit == 1 ? 255 : 0
            for y in 356..<388 {
                let row = base.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self)
                for x in (40 + cell * 18)..<(40 + (cell + 1) * 18) {
                    let offset = x * 4
                    row[offset] = value
                    row[offset + 1] = value
                    row[offset + 2] = value
                    row[offset + 3] = 255
                }
            }
        }
        return buffer
    }
}
