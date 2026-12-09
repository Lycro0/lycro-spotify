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
    @State private var shrunk = false
    @State private var gone = false
    @State private var word = false
    @State private var art = false
    @State private var finished = false

    var body: some View {
        GeometryReader { g in
            let yellow = LinearGradient(colors: [Color(red: 1, green: 0.93, blue: 0.55), Color(red: 0.99, green: 0.80, blue: 0.35)], startPoint: .topLeading, endPoint: .bottomTrailing)
            ZStack {
                Color(red: 1, green: 0.93, blue: 0.55).opacity(shrunk ? 0 : 1).ignoresSafeArea()
                ZStack {
                    RoundedRectangle(cornerRadius: shrunk ? 44 : 0, style: .continuous).fill(yellow)
                    BarsArt().frame(width: shrunk ? 140 : min(g.size.width, 420), height: shrunk ? 140 : min(g.size.width, 420)).opacity(art ? 1 : 0)
                }
                .frame(width: shrunk ? 180 : g.size.width, height: shrunk ? 180 : g.size.height)
                .scaleEffect(gone ? 1.25 : 1)
                .opacity(gone ? 0 : 1)
                .ignoresSafeArea()
                Text("L Y C R O").font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color(red: 0.13, green: 0.11, blue: 0.08))
                    .opacity(word && !shrunk ? 1 : 0)
                    .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 56)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .task {
            withAnimation(.easeOut(duration: 0.5)) { art = true }
            try? await Task.sleep(nanoseconds: 600_000_000)
            withAnimation(.easeOut(duration: 0.6)) { word = true }
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !finished else { return }
            withAnimation(.easeInOut(duration: 0.8)) { shrunk = true }
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !finished else { return }
            withAnimation(.easeIn(duration: 0.45)) { gone = true }
            try? await Task.sleep(nanoseconds: 450_000_000)
            finish()
        }
    }
    private func finish() { if !finished { finished = true; done() } }
}
