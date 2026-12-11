import SwiftUI
import UniformTypeIdentifiers

enum ToolSheet: String, Identifiable { case sort, dedupe, shuffle, filter, analyze, split, similar; var id: String { rawValue } }

struct PlaylistView: View {
    @EnvironmentObject var m: AppModel
    let playlist: PlaylistInfo
    @State private var original: [Track] = []
    @State private var working: [Track] = []
    @State private var loaded = false
    @State private var sheet: ToolSheet?
    @State private var levels: [SortLevel] = [SortLevel(key: .artist, ascending: true), SortLevel(key: .releaseDate, ascending: true)]
    @State private var lastKey: SortKey = .dateAdded
    @State private var criteria = Criteria()
    @State private var selecting = false
    @State private var selected = Set<UUID>()
    @State private var asking = false
    @State private var newName = ""
    @State private var share: ShareItem?
    @State private var search = ""
    @State private var tapped: Track?

    var dirty: Bool { working.map { $0.id } != original.map { $0.id } }
    var canModify: Bool { !playlist.isLiked && (playlist.ownerId == m.meId || playlist.collaborative) }
    var shown: [Track] { search.isEmpty ? working : working.filter { $0.name.localizedCaseInsensitiveContains(search) || $0.artistLine.localizedCaseInsensitiveContains(search) } }

    var body: some View {
        VStack(spacing: 0) {
            if !loaded {
                Spacer(); ProgressView("Loading songs…"); Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        header
                        ForEach(shown) { t in
                            TrackRow(track: t, detail: metric(t), selected: selecting ? selected.contains(t.id) : nil)
                                .padding(.horizontal, 16).padding(.vertical, 6)
                                .contentShape(Rectangle())
                                .onTapGesture { if selecting { if selected.contains(t.id) { selected.remove(t.id) } else { selected.insert(t.id) } } else { tapped = t } }
                        }
                    }
                }
                bottomBar
            }
        }
        .navigationTitle(playlist.name).navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search)
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { moreMenu } }
        .task { await load() }
        .sheet(item: $sheet) { s in
            Group {
                switch s {
                case .sort: SortSheet(levels: $levels) { applySort() }
                case .dedupe: DedupeSheet(tracks: working) { working = $0 }
                case .shuffle: ShuffleSheet { spread in working = Tools.shuffle(working, spreadArtists: spread); lastKey = .dateAdded }
                case .filter: FilterSheet(criteria: $criteria, tracks: working) { applyFilter() }
                case .analyze: AnalyzeSheet(tracks: working)
                case .split: SplitSheet(playlist: playlist, tracks: working)
                case .similar: SimilarSheet(tracks: working, name: playlist.name)
                }
            }
            .presentationDetents([.medium, .large])
            .environmentObject(m)
        }
        .confirmationDialog(tapped?.name ?? "", isPresented: Binding(get: { tapped != nil }, set: { if !$0 { tapped = nil } }), titleVisibility: .visible) {
            if let t = tapped {
                ForEach(Array(zip(t.artistIds, t.artists)), id: \.0) { id, name in
                    Button("Create playlist of all songs by \(name)") { m.artistTarget = ArtistRef(id: id, name: name, image: nil) }
                }
                if let u = t.spotifyURL { Button("Open in Spotify") { UIApplication.shared.open(u) } }
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $share) { item in
            VStack(spacing: 16) {
                Text("CSV ready").font(.headline)
                ShareLink(item: item.url) { GlassLabel(title: "Share / save file", icon: "square.and.arrow.up") }
            }.padding(30).presentationDetents([.height(200)])
        }
        .alert("New playlist name", isPresented: $asking) {
            TextField("Name", text: $newName)
            Button("Save") { saveNew() }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: pieces
    var header: some View {
        HStack(spacing: 12) {
            if playlist.isLiked { Image(systemName: "heart.fill").frame(width: 64, height: 64).background(m.theme.accent.opacity(0.35), in: RoundedRectangle(cornerRadius: 12)) }
            else { Cover(url: playlist.image, size: 64) }
            VStack(alignment: .leading) {
                Text("\(working.count) songs · \(working.reduce(0) { $0 + $1.durationMs } / 60000) min").font(.subheadline.weight(.semibold))
                Text(canModify ? "Changes are previews until you save" : "Read-only: you can still save results as a new playlist").font(.caption).foregroundStyle(m.theme.sub)
            }
            Spacer()
        }.padding(16)
    }

    var bottomBar: some View {
        VStack(spacing: 8) {
            if selecting {
                HStack {
                    Button { working.removeAll { selected.contains($0.id) }; selected = []; selecting = false } label: { GlassLabel(title: "Remove \(selected.count)", icon: "trash") }
                    Button { selecting = false; selected = [] } label: { GlassLabel(title: "Done", icon: "checkmark") }
                }
            } else {
                if dirty {
                    HStack {
                        if canModify {
                            Button { save() } label: { GlassLabel(title: "Update now", icon: "arrow.up.circle.fill") }
                            Button { m.enqueue(playlist, original: original, working: working, summary: "Reorder / edit") } label: { GlassLabel(title: "Add to queue", icon: "tray.and.arrow.down") }
                        }
                        Button { newName = playlist.name + " (sorted)"; asking = true } label: { GlassLabel(title: "Save as new", icon: "plus.circle") }
                        Button { working = original; lastKey = .dateAdded } label: { GlassLabel(title: "Reset", icon: "arrow.uturn.backward") }
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        tool("Sort", "arrow.up.arrow.down", .sort)
                        tool("Duplicates", "square.on.square", .dedupe)
                        tool("Shuffle", "shuffle", .shuffle)
                        tool("Filter", "line.3.horizontal.decrease", .filter)
                        tool("Analyze", "chart.pie", .analyze)
                        tool("Split", "square.split.2x2", .split)
                        tool("Similar", "sparkles", .similar)
                    }.padding(.horizontal, 16)
                }
            }
        }.padding(.vertical, 8)
    }
    func tool(_ t: String, _ i: String, _ s: ToolSheet) -> some View {
        Button { sheet = s } label: { GlassLabel(title: t, icon: i) }
    }

    var moreMenu: some View {
        Menu {
            Button { working.reverse(); } label: { Label("Reverse order", systemImage: "arrow.left.arrow.right") }
            Button { selecting = true } label: { Label("Select songs to remove", systemImage: "checkmark.circle") }
            Button { m.run("Liking songs…") { try await m.likeAll(working); return "Added \(working.count) songs to Liked Songs" } } label: { Label("Like all songs", systemImage: "heart") }
            Button { exportCSV() } label: { Label("Export CSV", systemImage: "tablecells") }
            Button { newName = playlist.name + " (copy)"; asking = true } label: { Label("Save a copy", systemImage: "doc.on.doc") }
        } label: { Image(systemName: "ellipsis.circle") }
    }

    // MARK: logic
    func metric(_ t: Track) -> String {
        let f = m.enrich.af[t.tid]
        func pct(_ v: Double?) -> String { v.map { "\(Int(($0 * 100).rounded()))%" } ?? "–" }
        switch lastKey {
        case .dateAdded:
            if let h = m.enrich.history { return h.stat(for: t).map { HistoryIndex.day($0.first) } ?? "never" }
            return String(t.addedAt.prefix(10))
        case .firstListened: return m.enrich.history?.stat(for: t).map { HistoryIndex.day($0.first) } ?? "never"
        case .lastListened: return m.enrich.history?.stat(for: t).map { HistoryIndex.day($0.last) } ?? "never"
        case .playCount: return m.enrich.history?.stat(for: t).map { "\($0.plays)×" } ?? "never"
        case .timeListened: return m.enrich.history?.stat(for: t).map { HistoryIndex.duration($0.ms) } ?? "never"
        case .releaseDate: return t.releaseDate
        case .popularity: return m.enrich.pop[t.tid].map { "\($0)" } ?? "–"
        case .tempo: return f.map { "\(Int($0.tempo.rounded())) BPM" } ?? "–"
        case .energy: return pct(f?.energy)
        case .danceability: return pct(f?.danceability)
        case .valence: return pct(f?.valence)
        case .acousticness: return pct(f?.acousticness)
        case .instrumentalness: return pct(f?.instrumentalness)
        case .speechiness: return pct(f?.speechiness)
        case .liveness: return pct(f?.liveness)
        case .loudness: return f.map { String(format: "%.1f dB", $0.loudness) } ?? "–"
        case .key: return f.map { Tools.keyName($0) } ?? "–"
        case .genre: return m.enrich.genres[t.artistIds.first ?? ""]?.first ?? "–"
        default: return t.durationText
        }
    }

    func load() async {
        guard !loaded else { return }
        m.setAccent(from: playlist.image)
        do {
            let t = try await m.loadTracks(playlist)
            if playlist.isLiked { m.setAccent(from: t.first?.image) }
            if let q = m.queued(playlist) { original = q.original; working = q.working } else { original = t; working = t }
            loaded = true
            await m.enrichTracks(original)
        } catch { m.errorText = error.localizedDescription; loaded = true }
    }

    func applySort() {
        let lv = levels
        if lv.contains(where: { $0.key.needsHistory }) && m.enrich.history == nil {
            m.errorText = "Import your Spotify data first (Settings → Listening history, or from the Sort screen)."
            return
        }
        lastKey = lv.first?.key ?? .title
        m.run("Sorting…") {
            await m.enrichTracks(working, report: true)
            try Task.checkCancellation()
            working = Tools.sort(working, levels: lv, e: m.enrich)
            return nil
        }
    }
    func applyFilter() {
        let c = criteria
        m.run("Filtering…") {
            await m.enrichTracks(working, report: true)
            try Task.checkCancellation()
            working = Tools.filter(working, c, e: m.enrich)
            return "\(working.count) songs match"
        }
    }
    func save() {
        let o = original, w = working, p = playlist
        m.run("Updating playlist…") {
            try await m.sync(p, original: o, working: w)
            original = w
            await m.refreshPlaylists()
            return "Playlist updated"
        }
    }
    func saveNew() {
        let w = working, n = newName
        m.run("Creating playlist…") {
            _ = try await m.createPlaylist(name: n, tracks: w)
            await m.refreshPlaylists()
            return "Saved “\(n)” (\(w.count) songs)"
        }
    }
    func exportCSV() {
        m.run("Preparing CSV…") {
            await m.enrichTracks(working, report: true)
            try Task.checkCancellation()
            let safe = playlist.name.replacingOccurrences(of: "/", with: "-")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe).csv")
            try Tools.csv(working, e: m.enrich).write(to: url, atomically: true, encoding: .utf8)
            share = ShareItem(url: url)
            return nil
        }
    }
}

// MARK: - Sheets
struct SheetFrame<Content: View>: View {
    let title: String
    let content: Content
    init(title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var m: AppModel
    var body: some View {
        NavigationStack {
            ZStack {
                Backdrop()
                ScrollView { VStack(alignment: .leading, spacing: 14) { content }.padding(16) }
            }
            .foregroundStyle(m.theme.text)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("Done") { dismiss() } } }
        }
    }
}

struct SortSheet: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) var dismiss
    @Binding var levels: [SortLevel]
    var apply: () -> Void
    var body: some View {
        SheetFrame(title: "Sort") {
            Card {
                Text("Sort by what I heard first").font(.headline)
                if let h = m.enrich.history {
                    Text("Uses your Spotify data: \(h.totalPlays) plays of \(h.tracks) songs (\(HistoryIndex.day(h.first)) → \(HistoryIndex.day(h.last))). Songs you never played go last.")
                        .font(.footnote).foregroundStyle(m.theme.sub)
                    HStack {
                        Button { levels = [SortLevel(key: .firstListened, ascending: true)]; apply(); dismiss() } label: { GlassLabel(title: "Oldest listens first", icon: "clock.arrow.circlepath") }
                        Button { levels = [SortLevel(key: .firstListened, ascending: false)]; apply(); dismiss() } label: { GlassLabel(title: "Newest", icon: "clock") }
                    }
                } else {
                    Text("Import your Spotify data export (the .zip from Spotify's “Extended streaming history”) to sort by when you first listened. It's read on this device and only per-song totals are kept.")
                        .font(.footnote).foregroundStyle(m.theme.sub)
                    HStack {
                        Button { DocPicker.shared.present { urls in m.importHistory(urls); dismiss() } } label: { GlassLabel(title: "Import .zip", icon: "square.and.arrow.down") }
                        Button { m.importHistoryFromClipboard(); dismiss() } label: { GlassLabel(title: "Paste from clipboard", icon: "doc.on.clipboard") }
                    }
                }
            }
            ForEach($levels) { $lv in
                Card {
                    HStack {
                        Picker("Sort by", selection: $lv.key) { ForEach(SortKey.allCases) { Text($0.title).tag($0) } }.labelsHidden()
                        Spacer()
                        Picker("Order", selection: $lv.ascending) { Text("A → Z / low → high").tag(true); Text("Z → A / high → low").tag(false) }.labelsHidden()
                    }
                    if lv.key.needsFeatures || lv.key == .popularity { Text("Uses ReccoBeats data").font(.caption).foregroundStyle(m.theme.sub) }
                }
            }
            HStack {
                Button { if levels.count < 4 { levels.append(SortLevel(key: .title, ascending: true)) } } label: { GlassLabel(title: "Add tie-breaker", icon: "plus") }
                if levels.count > 1 { Button { levels.removeLast() } label: { GlassLabel(title: "Remove", icon: "minus") } }
            }
            Button { apply(); dismiss() } label: {
                Text("Sort").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(m.theme.accent, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.black.opacity(0.85))
            }
            Text("Sorting is a preview. Use “Update playlist” to write it to Spotify (keeps Date Added when only the order changed) or “Save as new”.")
                .font(.footnote).foregroundStyle(m.theme.sub)
        }
    }
}

struct DedupeSheet: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) var dismiss
    let tracks: [Track]
    var apply: ([Track]) -> Void
    @State private var mode: Tools.DupMode = .sameSong
    var body: some View {
        let r = Tools.dedupe(tracks, mode: mode)
        SheetFrame(title: "Find duplicates") {
            Picker("Match", selection: $mode) { ForEach(Tools.DupMode.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            Text(r.removed.isEmpty ? "No duplicates found." : "\(r.removed.count) duplicate\(r.removed.count == 1 ? "" : "s") would be removed (first copy is kept):").font(.subheadline)
            ForEach(r.removed.prefix(40)) { t in TrackRow(track: t, detail: t.album) }
            if !r.removed.isEmpty {
                Button { apply(r.kept); dismiss() } label: {
                    Text("Remove \(r.removed.count) duplicates").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(m.theme.accent, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.black.opacity(0.85))
                }
            }
        }
    }
}

struct ShuffleSheet: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) var dismiss
    var apply: (Bool) -> Void
    @State private var spread = true
    var body: some View {
        SheetFrame(title: "Shuffle") {
            Toggle("Spread artists (avoid same artist back-to-back)", isOn: $spread)
            Button { apply(spread); dismiss() } label: {
                Text("Shuffle").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(m.theme.accent, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.black.opacity(0.85))
            }
        }
    }
}

struct FilterSheet: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) var dismiss
    @Binding var criteria: Criteria
    let tracks: [Track]
    var apply: () -> Void
    var body: some View {
        let genres = Tools.analyze(tracks, e: m.enrich).genres.map { $0.0 }
        let decades = Array(Set(tracks.map { $0.decade })).sorted()
        SheetFrame(title: "Filter") {
            TextField("Search title, artist, album", text: $criteria.text).padding(10).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            Picker("Explicit", selection: $criteria.explicitMode) { Text("Any").tag(0); Text("Explicit").tag(1); Text("Clean").tag(2) }.pickerStyle(.segmented)
            if !decades.isEmpty { Text("Decades").font(.headline); ChipGrid(items: decades, label: { $0 }, selection: $criteria.decades) }
            if !genres.isEmpty { Text("Genres").font(.headline); ChipGrid(items: genres, label: { $0.capitalized }, selection: $criteria.genres) }
            Text("Mood").font(.headline); ChipGrid(items: Mood.allCases, label: { $0.rawValue }, selection: $criteria.moods)
            Text("Key").font(.headline); ChipGrid(items: Array(0..<12), label: { Tools.keyNames[$0] }, selection: $criteria.keys)
            RangeRow(title: "Tempo", lo: $criteria.bpmLo, hi: $criteria.bpmHi, bounds: 0...250, fmt: { "\(Int($0))" })
            RangeRow(title: "Energy", lo: $criteria.energyLo, hi: $criteria.energyHi, bounds: 0...1)
            RangeRow(title: "Danceability", lo: $criteria.danceLo, hi: $criteria.danceHi, bounds: 0...1)
            RangeRow(title: "Mood (valence)", lo: $criteria.valenceLo, hi: $criteria.valenceHi, bounds: 0...1)
            HStack {
                Button { criteria = Criteria() } label: { GlassLabel(title: "Clear", icon: "xmark") }
                Button { apply(); dismiss() } label: {
                    Text("Apply filter").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(m.theme.accent, in: RoundedRectangle(cornerRadius: 14)).foregroundStyle(.black.opacity(0.85))
                }
            }
            Text("Filtering removes songs from the preview. Save the result as a new playlist (or reset).").font(.footnote).foregroundStyle(m.theme.sub)
        }
    }
}

struct AnalyzeSheet: View {
    @EnvironmentObject var m: AppModel
    let tracks: [Track]
    var body: some View {
        let a = Tools.analyze(tracks, e: m.enrich)
        SheetFrame(title: "Analysis") {
            Card {
                Text("\(a.count) songs · \(a.minutes / 60)h \(a.minutes % 60)m · \(a.explicitPct)% explicit").font(.subheadline.weight(.semibold))
                ForEach(a.avg.sorted { $0.key < $1.key }, id: \.key) { k, v in
                    HStack { Text(k); Spacer(); Text(k == "Tempo" ? "\(Int(v)) BPM" : k == "Loudness" ? String(format: "%.1f dB", v) : "\(Int(v * 100))%").foregroundStyle(m.theme.sub) }.font(.footnote)
                }
            }
            section("Genres", a.genres); section("Decades", a.decades); section("Moods", a.moods); section("Top artists", a.artists)
        }
    }
    @ViewBuilder func section(_ t: String, _ rows: [(String, Int)]) -> some View {
        if !rows.isEmpty {
            Card {
                Text(t).font(.headline)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in BarRow(label: r.0.capitalized, value: r.1, maxValue: rows.map { $0.1 }.max() ?? 1) }
            }
        }
    }
}

struct SplitSheet: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) var dismiss
    let playlist: PlaylistInfo
    let tracks: [Track]
    @State private var by: Tools.SplitBy = .decade
    @State private var minSize = 3
    var body: some View {
        let groups = Tools.split(tracks, by: by, e: m.enrich, minSize: minSize)
        SheetFrame(title: "Split into playlists") {
            Picker("Split by", selection: $by) { ForEach(Tools.SplitBy.allCases) { Text($0.rawValue).tag($0) } }
            Stepper("Minimum songs per playlist: \(minSize)", value: $minSize, in: 1...50)
            ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                HStack { Text(g.0); Spacer(); Text("\(g.1.count)").foregroundStyle(m.theme.sub) }.padding(10).glass(12)
            }
            if !groups.isEmpty {
                Button {
                    let gs = groups, base = playlist.name
                    dismiss()
                    m.run("Creating \(gs.count) playlists…") {
                        for (i, g) in gs.enumerated() {
                            _ = try await m.createPlaylist(name: "\(base) – \(g.0)", tracks: g.1)
                            m.setProgress(i + 1, gs.count)
                        }
                        await m.refreshPlaylists()
                        return "Created \(gs.count) playlists"
                    }
                } label: {
                    Text("Create \(groups.count) playlists").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(m.theme.accent, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.black.opacity(0.85))
                }
            }
        }
    }
}

struct SimilarSheet: View {
    @EnvironmentObject var m: AppModel
    let tracks: [Track]
    let name: String
    @State private var recs: [Rec] = []
    @State private var loading = false
    var body: some View {
        SheetFrame(title: "Similar songs") {
            Button { go() } label: { GlassLabel(title: recs.isEmpty ? "Find similar songs" : "Find more", icon: "sparkles") }
            if loading { ProgressView() }
            if !recs.isEmpty { SaveRecsBar(recs: recs, name: "More like \(name)"); RecList(recs: recs) }
        }
    }
    func go() {
        loading = true
        Task {
            let seeds = tracks.filter { !$0.isLocal }.shuffled().prefix(5).map { $0.tid }
            do { recs = try await Recco.recommend(seeds: Array(seeds), size: 30, targets: [:]) } catch { m.errorText = error.localizedDescription }
            loading = false
        }
    }
}
