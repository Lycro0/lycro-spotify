import SwiftUI

/// Progress card that can be minimised into a draggable floating bubble. Work keeps running either way.
struct BusyOverlay: View {
    @EnvironmentObject var m: AppModel
    @State private var pos: CGPoint? = nil
    @GestureState private var drag: CGSize = .zero

    var body: some View {
        GeometryReader { g in
            if let b = m.busy {
                if m.busyMinimized {
                    let base = pos ?? CGPoint(x: g.size.width - 40, y: g.size.height * 0.35)
                    bubble
                        .position(x: base.x + drag.width, y: base.y + drag.height)
                        .gesture(
                            DragGesture(minimumDistance: 6)
                                .updating($drag) { v, s, _ in s = v.translation }
                                .onEnded { v in
                                    let x = base.x + v.translation.width
                                    let y = min(max(base.y + v.translation.height, 90), g.size.height - 140)
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                        pos = CGPoint(x: x < g.size.width / 2 ? 40 : g.size.width - 40, y: y)
                                    }
                                }
                        )
                        .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { m.busyMinimized = false } }
                        .transition(.scale.combined(with: .opacity))
                } else {
                    ZStack {
                        // shield: blocks taps reaching the screen behind; tapping it minimises
                        Color.black.opacity(0.25).ignoresSafeArea().contentShape(Rectangle())
                            .onTapGesture { m.busyMinimized = true }
                        card(b)
                    }
                    .frame(width: g.size.width, height: g.size.height)
                    .transition(.opacity)
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: m.busy)
        .animation(.easeInOut(duration: 0.2), value: m.busyMinimized)
        .allowsHitTesting(m.busy != nil)
    }

    var bubble: some View {
        ZStack {
            if let p = m.progress {
                Circle().stroke(Color.white.opacity(0.15), lineWidth: 4)
                Circle().trim(from: 0, to: p).stroke(m.theme.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90)).animation(.linear(duration: 0.25), value: p)
            }
            ProgressView()
        }
        .padding(8).frame(width: 56, height: 56).glass(28)
    }

    func card(_ title: String) -> some View {
        VStack(spacing: 10) {
            ProgressView().controlSize(.large)
            Text(title).font(.subheadline.weight(.semibold))
            if m.progressTotal > 0 {
                Text("\(m.progressDone)/\(m.progressTotal)").font(.footnote.monospacedDigit()).foregroundStyle(m.theme.sub)
            }
            if let p = m.progress { ProgressView(value: p).frame(width: 150) }
            if !m.progressNote.isEmpty { Text(m.progressNote).font(.caption).foregroundStyle(m.theme.sub).multilineTextAlignment(.center) }
            Text("Minimise").font(.caption.weight(.semibold)).foregroundStyle(m.theme.sub)
                .frame(maxWidth: .infinity).padding(.vertical, 12)
        }
        .padding(22).frame(width: 260).glass(22)
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onTapGesture { m.busyMinimized = true }
    }
}
