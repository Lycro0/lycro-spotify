import SwiftUI
import UIKit

struct RGB: Codable, Equatable { var r: Double; var g: Double; var b: Double }

struct AppTheme {
    let accent: Color, bg: Color, bg2: Color, text: Color, sub: Color
    static let fallback = RGB(r: 0.98, g: 0.82, b: 0.36)
    init(_ c: RGB) {
        let ui = UIColor(red: c.r, green: c.g, blue: c.b, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let sat = Double(max(0.3, min(s, 0.9)))
        accent = Color(hue: Double(h), saturation: sat, brightness: Double(max(0.8, min(b + 0.15, 1))))
        bg = Color(hue: Double(h), saturation: min(sat, 0.65), brightness: 0.22)
        bg2 = Color(hue: Double(h), saturation: min(sat, 0.7), brightness: 0.09)
        text = Color(hue: Double(h), saturation: 0.10, brightness: 0.97)
        sub = Color(hue: Double(h), saturation: 0.18, brightness: 0.75)
    }
}

enum CoverColor {
    static func dominant(_ img: UIImage) -> RGB? {
        guard let cg = img.cgImage else { return nil }
        let w = 24, h = 24
        var data = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var r = 0.0, g = 0.0, b = 0.0, wt = 0.0
        for i in stride(from: 0, to: data.count, by: 4) {
            let rr = Double(data[i]) / 255, gg = Double(data[i + 1]) / 255, bb = Double(data[i + 2]) / 255
            let mx = max(rr, gg, bb), mn = min(rr, gg, bb)
            let sat = mx == 0 ? 0 : (mx - mn) / mx
            let weight = 0.05 + sat * sat * mx
            r += rr * weight; g += gg * weight; b += bb * weight; wt += weight
        }
        guard wt > 0 else { return nil }
        return RGB(r: r / wt, g: g / wt, b: b / wt)
    }
    static func dominant(url: URL) async -> RGB? {
        guard let (d, _) = try? await URLSession.shared.data(from: url), let img = UIImage(data: d) else { return nil }
        return dominant(img)
    }
}

extension View {
    @ViewBuilder func glass(_ radius: CGFloat = 18) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            self.fallbackGlass(radius)
        }
        #else
        self.fallbackGlass(radius)
        #endif
    }
    func fallbackGlass(_ radius: CGFloat) -> some View {
        self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
    }
}

struct Backdrop: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        let t = m.theme
        LinearGradient(colors: [t.bg, t.bg2], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .animation(.easeInOut(duration: m.reduceEffects ? 0.01 : 2.5), value: m.accent)
    }
}
