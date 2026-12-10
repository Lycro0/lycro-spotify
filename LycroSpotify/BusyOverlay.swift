import SwiftUI

/// Progress cards for running jobs. Each can be minimised into a draggable bubble, expanded again, or cancelled.
struct BusyOverlay: View {
    @EnvironmentObject var m: AppModel

    var body: some View {
        GeometryReader { g in
            let expanded = m.jobs.filter { !$0.minimized }
            ZStack {
                if !expanded.isEmpty {
                    Color.black.opacity(0.25).ignoresSafeArea().contentShape(Rectangle())
                        .onTapGesture { for i in m.jobs.indices { m.jobs[i].minimized = true } }
                    VStack(spacing: 12) {
                        ForEach(expanded) { j in JobCard(job: j) }
                    }
                    .frame(width: g.size.width, height: g.size.height)
                }
                ForEach(Array(m.jobs.enumerated()), id: \.element.id) { idx, j in
                    if j.minimized { JobBubble(job: j, index: idx, size: g.size) }
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .animation(.easeInOut(duration: 0.2), value: m.jobs.map { $0.minimized })
        .animation(.easeInOut(duration: 0.2), value: m.jobs.count)
        .allowsHitTesting(!m.jobs.isEmpty)
    }
}

struct JobCard: View {
    @EnvironmentObject var m: AppModel
    let job: Job
    var body: some View {
        VStack(spacing: 10) {
            ProgressView().controlSize(.large)
            Text(job.title).font(.subheadline.weight(.semibold))
            if job.total > 0 {
                Text("\(job.done)/\(job.total)").font(.footnote.monospacedDigit()).foregroundStyle(m.theme.sub)
            }
            if let p = job.fraction { ProgressView(value: p).frame(width: 150) }
            if !job.note.isEmpty { Text(job.note).font(.caption).foregroundStyle(m.theme.sub).multilineTextAlignment(.center) }
            HStack(spacing: 10) {
                Button { set(minimized: true) } label: {
                    Text("Minimise").font(.caption.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(Color.white.opacity(0.1), in: Capsule()).contentShape(Capsule())
                }.buttonStyle(.plain)
                Button { m.cancel(job.id) } label: {
                    Text("Cancel").font(.caption.weight(.semibold)).foregroundStyle(.red).frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(Color.red.opacity(0.15), in: Capsule()).contentShape(Capsule())
                }.buttonStyle(.plain)
            }.padding(.top, 4)
        }
        .padding(22).frame(width: 270).glass(22)
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
    func set(minimized: Bool) { if let i = m.jobs.firstIndex(where: { $0.id == job.id }) { m.jobs[i].minimized = minimized } }
}

struct JobBubble: View {
    @EnvironmentObject var m: AppModel
    let job: Job
    let index: Int
    let size: CGSize
    @State private var pos: CGPoint? = nil
    @GestureState private var drag: CGSize = .zero

    var body: some View {
        let base = pos ?? CGPoint(x: size.width - 40, y: size.height * 0.3 + CGFloat(index) * 70)
        ZStack {
            Circle().fill(Color.black.opacity(0.001))
            if let p = job.fraction {
                Circle().stroke(Color.white.opacity(0.15), lineWidth: 4)
                Circle().trim(from: 0, to: p).stroke(m.theme.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90)).animation(.linear(duration: 0.25), value: p)
            }
            ProgressView()
        }
        .padding(8).frame(width: 56, height: 56).glass(28)
        .contentShape(Circle())
        .position(x: base.x + drag.width, y: base.y + drag.height)
        .gesture(
            DragGesture(minimumDistance: 6)
                .updating($drag) { v, s, _ in s = v.translation }
                .onEnded { v in
                    let x = base.x + v.translation.width
                    let y = min(max(base.y + v.translation.height, 90), size.height - 140)
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        pos = CGPoint(x: x < size.width / 2 ? 40 : size.width - 40, y: y)
                    }
                }
        )
        .onTapGesture { if let i = m.jobs.firstIndex(where: { $0.id == job.id }) { m.jobs[i].minimized = false } }
        .transition(.scale.combined(with: .opacity))
    }
}
