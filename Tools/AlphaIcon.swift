// Rebuild the opaque iOS app icon from the repository root with swift Tools/AlphaIcon.swift.
import CoreGraphics
import Foundation
import ImageIO

let rgb = CGColorSpaceCreateDeviceRGB()
let canvas = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8,
                       bytesPerRow: 4096, space: rgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func color(_ value: Int) -> CGColor {
    CGColor(red: CGFloat(value >> 16) / 255, green: CGFloat(value >> 8 & 255) / 255,
            blue: CGFloat(value & 255) / 255, alpha: 1)
}
func wash(_ a: Int, _ b: Int) {
    let gradient = CGGradient(colorsSpace: rgb, colors: [color(a), color(b)] as CFArray, locations: nil)!
    canvas.drawLinearGradient(gradient, start: CGPoint(x: 220, y: 930), end: CGPoint(x: 760, y: 94),
                              options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}
wash(0x123b41, 0x041019)
canvas.setLineCap(.round)
canvas.setLineJoin(.round)
canvas.setStrokeColor(color(0x205257))
canvas.setLineWidth(9)
canvas.addArc(center: CGPoint(x: 512, y: 512), radius: 362, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
canvas.strokePath()
for n in 0..<12 {
    let angle = CGFloat(n) * .pi / 6
    let r: CGFloat = n % 3 == 0 ? 307 : 338
    canvas.setStrokeColor(color(n % 3 == 0 ? 0x92c7bd : 0x397074))
    canvas.setLineWidth(n % 3 == 0 ? 20 : 10)
    canvas.move(to: CGPoint(x: 512 + r*cos(angle), y: 512 + r*sin(angle)))
    canvas.addLine(to: CGPoint(x: 512 + 360*cos(angle), y: 512 + 360*sin(angle)))
    canvas.strokePath()
}
let arrow = CGMutablePath()
arrow.move(to: CGPoint(x: 725, y: 819))
arrow.addLine(to: CGPoint(x: 176, y: 468))
arrow.addLine(to: CGPoint(x: 456, y: 437))
arrow.addLine(to: CGPoint(x: 604, y: 197))
arrow.closeSubpath()
canvas.addPath(arrow)
canvas.clip(using: .winding)
wash(0xb1ffdf, 0x16cebe)
let output = URL(fileURLWithPath: "NavigationExperiment/AlphaAssets.xcassets/AppIcon.appiconset/Ride.png")
let writer = CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(writer, canvas.makeImage()!, nil)
precondition(CGImageDestinationFinalize(writer))
