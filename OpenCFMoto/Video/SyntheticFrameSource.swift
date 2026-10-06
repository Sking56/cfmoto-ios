import CoreVideo
import CoreGraphics
import CoreText
import Foundation

public enum SyntheticPattern: Sendable { case calibration, dashboard }

public struct SyntheticFrameSource {
    public let width: Int
    public let height: Int
    public let pattern: SyntheticPattern

    public init(width: Int, height: Int, pattern: SyntheticPattern = .calibration) throws {
        guard width >= 16, height >= 16, width <= 4096, height <= 4096,
              width.isMultiple(of: 16), height.isMultiple(of: 16) else { throw VideoError.invalidConfiguration }
        self.width = width; self.height = height; self.pattern = pattern
    }

    public func frame(sequence: UInt64) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        let status = CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attributes, &buffer)
        guard status == kCVReturnSuccess, let buffer else { throw VideoError.frameworkFailure(status) }
        let lockStatus = CVPixelBufferLockBaseAddress(buffer, [])
        guard lockStatus == kCVReturnSuccess else { throw VideoError.frameworkFailure(lockStatus) }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw VideoError.invalidFrame }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let markerWidth = max(16, width / 8)
        let markerX = Int(sequence % UInt64((width - markerWidth) / 16 + 1)) * 16
        for y in 0..<height {
            let row = base.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self)
            for x in 0..<width {
                let offset = x * 4
                var red: UInt8 = 20, green: UInt8 = 20, blue: UInt8 = 20
                if y < height * 3 / 4 {
                    switch min(2, x * 3 / width) {
                    case 0: red = 240
                    case 1: green = 240
                    default: blue = 240
                    }
                } else if (markerX..<(markerX + markerWidth)).contains(x) {
                    red = 240; green = 240; blue = 240
                }
                row[offset] = blue; row[offset + 1] = green; row[offset + 2] = red; row[offset + 3] = 255
            }
        }
        if pattern == .dashboard {
            guard let context = CGContext(data: base, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: stride, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue) else {
                throw VideoError.invalidFrame
            }
            context.setFillColor(CGColor(gray: 0.04, alpha: 1))
            context.fill(CGRect(x: 0, y: height / 4, width: width, height: height / 4))
            let font = CTFontCreateWithName("Helvetica-Bold" as CFString, CGFloat(min(36, height / 10)), nil)
            let text = NSAttributedString(string: "HELLO 450NK", attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)
            ])
            let line = CTLineCreateWithAttributedString(text)
            context.textPosition = CGPoint(x: (CGFloat(width) - CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))) / 2,
                                          y: CGFloat(height * 3 / 8 - height / 25))
            CTLineDraw(line, context)
        }
        return buffer
    }
}
