import SwiftUI

struct BarsArt: View {
    var body: some View {
        GeometryReader { g in
            let hs: [CGFloat] = [0.22, 0.34, 0.46, 0.58, 0.70]
            HStack(alignment: .center, spacing: g.size.width * 0.055) {
                ForEach(0..<5, id: \.self) { i in
                    Capsule().fill(Color(red: 0.13, green: 0.11, blue: 0.08))
                        .frame(width: g.size.width * 0.094, height: g.size.height * hs[i])
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
    }
}

struct IntroView: View {
    var done: () -> Void
    @State private var grown = false
    @State private var word = false
    @State private var spread = false
    @State private var open = false
    @State private var finished = false
    private let ink = Color(red: 0.13, green: 0.11, blue: 0.08)
    private let hs: [CGFloat] = [0.22, 0.34, 0.46, 0.58, 0.70]

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let yellow = LinearGradient(colors: [Color(red: 1, green: 0.93, blue: 0.55), Color(red: 0.99, green: 0.80, blue: 0.35)], startPoint: .topLeading, endPoint: .bottomTrailing)
            ZStack {
                // two halves of one full-screen yellow sheet that slide apart
                HStack(spacing: 0) {
                    yellow.frame(width: w / 2 + 1, height: h).offset(x: open ? -w * 0.55 : 0)
                    yellow.frame(width: w / 2 + 1, height: h).offset(x: open ? w * 0.55 : 0)
                }
                .frame(width: w, height: h)
                .overlay(
                    // the sheet is one gradient: draw it once full-size behind the halves until they part
                    yellow.frame(width: w, height: h).opacity(open ? 0 : 1)
                )
                // bars: grow in, then fly outward from the centre
                ForEach(0..<5, id: \.self) { i in
                    let bw = min(w, 420) * 0.094
                    let gap = min(w, 420) * 0.055
                    let x = CGFloat(i - 2) * (bw + gap)
                    let bh = min(w, 420) * hs[i] * (grown ? 1 : 0.02)
                    Capsule().fill(ink)
                        .frame(width: bw, height: bh)
                        .offset(x: spread ? x * 7 : x, y: spread ? (i % 2 == 0 ? -h * 0.15 : h * 0.15) : 0)
                        .scaleEffect(y: spread ? 3.5 : 1)
                        .opacity(spread ? 0 : 1)
                        .animation(.spring(response: 0.7, dampingFraction: 0.7).delay(Double(i) * 0.07), value: grown)
                        .animation(.easeIn(duration: 0.65).delay(Double(abs(i - 2)) * 0.04), value: spread)
                }
                .frame(width: w, height: h)
                Text("L Y C R O").font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(ink)
                    .opacity(word && !spread ? 1 : 0)
                    .frame(width: w, height: h, alignment: .bottom).padding(.bottom, 0)
                    .offset(y: -80)
            }
            .frame(width: w, height: h)
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .task {
            grown = true
            try? await Task.sleep(nanoseconds: 700_000_000)
            withAnimation(.easeOut(duration: 0.5)) { word = true }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !finished else { return }
            spread = true
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !finished else { return }
            withAnimation(.easeInOut(duration: 0.7)) { open = true }
            try? await Task.sleep(nanoseconds: 750_000_000)
            finish()
        }
    }
    private func finish() { if !finished { finished = true; done() } }
}
