import CoreGraphics
import CoreVideo
import Foundation
import NavManeuvers
import NavGeometry

public struct ProjectionRenderer {
    public enum RenderError: Error {
        case pixelBuffer(CVReturn)
        case drawingContext
    }

    public init() {}

    public func render(_ card: DashboardCard, counter: UInt32) throws -> CVPixelBuffer {
        let artwork = try ManeuverRenderer().render(card, theme: .dark, units: .imperial)
        return try renderArtwork(artwork, counter: counter)
    }

    public func render(_ frame: GeometryFrame, counter: UInt32) throws -> CVPixelBuffer {
        try renderWithPreview(frame, counter: counter).buffer
    }

    public func renderWithPreview(_ frame: GeometryFrame, counter: UInt32, fullArtwork: Bool = false, theme: CardTheme = .dark, notice: RerouteNotice = .none, units: RideUnits = .imperial) throws -> (buffer: CVPixelBuffer, image: CGImage) {
        let artwork = try GeometryRenderer().render(frame, theme: theme, units: units, notice: notice)
        return (try renderArtwork(artwork, counter: counter, fullArtwork: fullArtwork), artwork)
    }

    public func renderDashboard(_ frame: GeometryFrame) throws -> CVPixelBuffer {
        try renderWithPreview(frame, counter: 0, fullArtwork: true).buffer
    }

    private func renderArtwork(_ artwork: CGImage, counter: UInt32, fullArtwork: Bool = false) throws -> CVPixelBuffer {
        var result: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        let creation = CVPixelBufferCreate(kCFAllocatorDefault, 800, 400, kCVPixelFormatType_32BGRA,
                                           attributes, &result)
        guard creation == kCVReturnSuccess, let buffer = result else { throw RenderError.pixelBuffer(creation) }
        let lock = CVPixelBufferLockBaseAddress(buffer, [])
        guard lock == kCVReturnSuccess else { throw RenderError.pixelBuffer(lock) }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw RenderError.drawingContext }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let bitmap = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let context = CGContext(data: base, width: 800, height: 400, bitsPerComponent: 8,
                                      bytesPerRow: stride, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: bitmap) else { throw RenderError.drawingContext }
        context.setFillColor(CGColor(red: 9 / 255.0, green: 19 / 255.0, blue: 24 / 255.0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 800, height: 400))
        // Quartz is bottom-up. Keep the entire card upright and above the marker strip.
        context.interpolationQuality = .high
        context.draw(artwork, in: fullArtwork ? CGRect(x: 0, y: 0, width: 800, height: 400) : CGRect(x: 50, y: 50, width: 700, height: 350))
        context.flush()

        if fullArtwork { return buffer }

        // NAV-0 marker in pixel-buffer row order, independent of Quartz coordinates.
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
