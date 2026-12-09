import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Renders the 1024x1024 app icon: ascending dark "sorted" bars on a pastel yellow gradient.
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let S = 1024
let cs = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let grad = CGGradient(colorsSpace: cs, colors: [
    CGColor(red: 1.0, green: 0.93, blue: 0.55, alpha: 1),
    CGColor(red: 0.99, green: 0.80, blue: 0.35, alpha: 1)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: CGFloat(S)), end: CGPoint(x: CGFloat(S), y: 0), options: [])
let heights: [CGFloat] = [0.22, 0.34, 0.46, 0.58, 0.70]
let barW: CGFloat = 96, gap: CGFloat = 56
let total = CGFloat(heights.count) * barW + CGFloat(heights.count - 1) * gap
var x = (CGFloat(S) - total) / 2
ctx.setFillColor(CGColor(red: 0.13, green: 0.11, blue: 0.08, alpha: 1))
for h in heights {
    let hh = h * CGFloat(S)
    let rect = CGRect(x: x, y: (CGFloat(S) - hh) / 2 - 20 + (hh * 0), width: barW, height: hh)
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: barW / 2, cornerHeight: barW / 2, transform: nil))
    ctx.fillPath()
    x += barW + gap
}
let img = ctx.makeImage()!
let url = URL(fileURLWithPath: out) as CFURL
let dest = CGImageDestinationCreateWithURL(url, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, img, nil)
CGImageDestinationFinalize(dest)
