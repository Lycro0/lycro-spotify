import SwiftUI

struct Cover: View {
    let url: String?
    var size: CGFloat = 48
    var body: some View {
        AsyncImage(url: url.flatMap { URL(string: $0) }) { img in img.resizable().scaledToFill() } placeholder: { Color.white.opacity(0.08) }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.18, style: .continuous))
    }
}

struct GlassLabel: View {
    let title: String
    let icon: String
    var body: some View {
        Label(title, systemImage: icon)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14).padding(.vertical, 10)
            .glass(14)
    }
}

struct Card<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View { VStack(alignment: .leading, spacing: 10) { content }.padding(14).frame(maxWidth: .infinity, alignment: .leading).glass(20) }
}

struct ChipGrid<T: Hashable>: View {
    let items: [T]
    let label: (T) -> String
    @Binding var selection: Set<T>
    @EnvironmentObject var m: AppModel
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(items, id: \.self) { it in
                let on = selection.contains(it)
                Text(label(it)).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .frame(maxWidth: .infinity)
                    .background(on ? m.theme.accent : Color.white.opacity(0.08), in: Capsule())
                    .foregroundStyle(on ? Color.black.opacity(0.85) : m.theme.text)
                    .onTapGesture { if on { selection.remove(it) } else { selection.insert(it) } }
            }
        }
    }
}

struct TrackRow: View {
    @EnvironmentObject var m: AppModel
    let track: Track
    var detail: String = ""
    var selected: Bool? = nil
    var body: some View {
        HStack(spacing: 12) {
            if let s = selected { Image(systemName: s ? "checkmark.circle.fill" : "circle").foregroundStyle(s ? m.theme.accent : m.theme.sub) }
            Cover(url: track.image, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(track.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if track.explicit { Text("E").font(.system(size: 9, weight: .bold)).padding(2).background(m.theme.sub.opacity(0.3), in: RoundedRectangle(cornerRadius: 3)) }
                }
                Text(track.artistLine).font(.caption).foregroundStyle(m.theme.sub).lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(detail).font(.caption.monospacedDigit()).foregroundStyle(m.theme.sub).lineLimit(1).minimumScaleFactor(0.7)
        }
        .contentShape(Rectangle())
        .contextMenu {
            ForEach(Array(zip(track.artistIds, track.artists)), id: \.0) { id, name in
                Button { m.artistTarget = ArtistRef(id: id, name: name, image: nil) } label: { Label("All songs by \(name)…", systemImage: "person.crop.circle.badge.plus") }
            }
            if let u = track.spotifyURL { Link(destination: u) { Label("Open in Spotify", systemImage: "arrow.up.right.square") } }
            if let y = track.youtubeURL { Link(destination: y) { Label("Search on YouTube Music", systemImage: "play.rectangle") } }
        }
    }
}

struct RangeRow: View {
    let title: String
    @Binding var lo: Double
    @Binding var hi: Double
    let bounds: ClosedRange<Double>
    var fmt: (Double) -> String = { String(format: "%.2f", $0) }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack { Text(title).font(.subheadline.weight(.semibold)); Spacer(); Text("\(fmt(lo)) – \(fmt(hi))").font(.caption.monospacedDigit()) }
            Slider(value: Binding(get: { lo }, set: { lo = min($0, hi) }), in: bounds)
            Slider(value: Binding(get: { hi }, set: { hi = max($0, lo) }), in: bounds)
        }
    }
}

struct BarRow: View {
    let label: String
    let value: Int
    let maxValue: Int
    @EnvironmentObject var m: AppModel
    var body: some View {
        HStack(spacing: 8) {
            Text(label).font(.caption).frame(width: 96, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
            GeometryReader { g in
                Capsule().fill(m.theme.accent).frame(width: max(4, g.size.width * CGFloat(value) / CGFloat(max(maxValue, 1))))
            }.frame(height: 8)
            Text("\(value)").font(.caption.monospacedDigit()).foregroundStyle(m.theme.sub)
        }
    }
}

struct ShareItem: Identifiable { let id = UUID(); let url: URL }

struct SaveRecsBar: View {
    @EnvironmentObject var m: AppModel
    let recs: [Rec]
    @State var name: String
    @State private var asking = false
    var body: some View {
        Button { asking = true } label: { GlassLabel(title: "Save \(recs.count) songs as playlist", icon: "plus.circle") }
            .alert("Playlist name", isPresented: $asking) {
                TextField("Name", text: $name)
                Button("Save") {
                    m.run("Creating playlist…") {
                        let j = try await m.api.send("POST", "/me/playlists", body: ["name": name, "public": !m.privatePlaylists, "description": "Made with Lycro Spotify"] as [String: Any])
                        guard let id = j["id"] as? String else { return nil }
                        try await m.addUris(id, recs.map { "spotify:track:\($0.id)" })
                        await m.refreshPlaylists()
                        return "Saved “\(name)”"
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
    }
}

struct RecList: View {
    @EnvironmentObject var m: AppModel
    let recs: [Rec]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(recs) { r in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(r.artist).font(.caption).foregroundStyle(m.theme.sub).lineLimit(1)
                    }
                    Spacer()
                    if let u = URL(string: "https://open.spotify.com/track/\(r.id)") { Link(destination: u) { Image(systemName: "arrow.up.right.square") } }
                }.padding(.vertical, 8)
                Divider().opacity(0.2)
            }
        }
    }
}
