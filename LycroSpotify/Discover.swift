import SwiftUI

struct DiscoverView: View {
    @EnvironmentObject var m: AppModel
    @State private var vibe = ""
    @State private var link = ""
    @State private var recs: [Rec] = []
    @State private var title = "Discover mix"
    @State private var loading = false
    @State private var showHist = false
    let quick = ["Chill study", "Gym hype", "Rainy day sad", "Feel good summer", "Late night drive", "Party dance", "Romantic dinner", "Angry rage"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Card {
                        Text("Mood playlist").font(.headline)
                        Text("Describe the vibe. Songs are picked from your own taste, tuned to match.").font(.footnote).foregroundStyle(m.theme.sub)
                        TextField("e.g. chill rainy study session", text: $vibe).padding(10).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack { ForEach(quick, id: \.self) { q in Button { vibe = q } label: { Text(q).font(.caption.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 6).background(Color.white.opacity(0.1), in: Capsule()) } } }
                        }
                        Button { mood() } label: { GlassLabel(title: "Generate", icon: "wand.and.stars") }.disabled(vibe.isEmpty)
                    }
                    Card {
                        Text("From my listening history").font(.headline)
                        Text("Make a playlist from your Spotify data: filter by play count, years, artist, and more.").font(.footnote).foregroundStyle(m.theme.sub)
                        Button { showHist = true } label: { GlassLabel(title: "Build from history", icon: "clock.arrow.circlepath") }
                    }
                    Card {
                        Text("Daily discover").font(.headline)
                        Text("Fresh songs based on what you've been playing lately.").font(.footnote).foregroundStyle(m.theme.sub)
                        Button { daily() } label: { GlassLabel(title: "Find new music", icon: "sparkles") }
                    }
                    Card {
                        Text("Similar to a song").font(.headline)
                        TextField("Paste a Spotify song link", text: $link).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding(10).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                        Button { similar() } label: { GlassLabel(title: "Find similar", icon: "arrow.triangle.branch") }.disabled(link.isEmpty)
                    }
                    if loading { ProgressView().frame(maxWidth: .infinity) }
                    if !recs.isEmpty {
                        Card { SaveRecsBar(recs: recs, name: title); RecList(recs: recs) }
                    }
                }.padding(16)
            }
            .navigationTitle("Discover")
            .sheet(isPresented: $showHist) { HistoryPlaylistSheet().environmentObject(m).presentationDetents([.large]) }
        }
    }

    func topSeeds(_ range: String) async throws -> [String] {
        let j = try await m.api.send("GET", "/me/top/tracks", query: ["limit": "30", "time_range": range])
        let ids = ((j["items"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }
        return Array(ids.shuffled().prefix(5))
    }
    func go(_ name: String, _ work: @escaping () async throws -> [Rec]) {
        title = name; loading = true; recs = []
        Task {
            do { recs = try await work(); if recs.isEmpty { m.say("No results, try different words") } }
            catch { m.errorText = error.localizedDescription }
            loading = false
        }
    }
    func mood() {
        let v = vibe
        go(v.capitalized) {
            let seeds = try await topSeeds("medium_term")
            return try await Recco.recommend(seeds: seeds, size: 30, targets: Tools.targets(forMood: v))
        }
    }
    func daily() { go("Daily discover") { try await Recco.recommend(seeds: try await topSeeds("short_term"), size: 30, targets: [:]) } }
    func similar() {
        let l = link
        let id = l.components(separatedBy: "track/").last?.components(separatedBy: CharacterSet(charactersIn: "?/")).first ?? l.components(separatedBy: ":").last ?? l
        go("Similar songs") { try await Recco.recommend(seeds: [id], size: 30, targets: [:]) }
    }
}

struct StatsView: View {
    @EnvironmentObject var m: AppModel
    @State private var range = "medium_term"
    @State private var tracks: [Track] = []
    @State private var artists: [(String, String?, [String])] = []
    @State private var recent: [Track] = []
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let h = m.enrich.history { HistoryStatsCard(h: h) }
                    Text("From your Spotify account").font(.headline).padding(.top, 4)
                    Picker("Range", selection: $range) {
                        Text("4 weeks").tag("short_term"); Text("6 months").tag("medium_term"); Text("All time").tag("long_term")
                    }.pickerStyle(.segmented)
                    let g = genreCounts()
                    if !g.isEmpty {
                        Card { Text("Top genres").font(.headline); ForEach(Array(g.enumerated()), id: \.offset) { _, r in BarRow(label: r.0.capitalized, value: r.1, maxValue: g.first?.1 ?? 1) } }
                    }
                    Card {
                        Text("Top songs").font(.headline)
                        ForEach(Array(tracks.prefix(20).enumerated()), id: \.element.id) { i, t in
                            HStack { Text("\(i + 1)").font(.caption.monospacedDigit()).frame(width: 22); TrackRow(track: t, detail: "") }
                        }
                    }
                    Card {
                        Text("Top artists").font(.headline)
                        ForEach(Array(artists.prefix(20).enumerated()), id: \.offset) { i, a in
                            HStack(spacing: 10) { Text("\(i + 1)").font(.caption.monospacedDigit()).frame(width: 22); Cover(url: a.1, size: 40).clipShape(Circle()); Text(a.0).font(.subheadline.weight(.semibold)); Spacer() }
                        }
                    }
                    if !recent.isEmpty {
                        Card { Text("Recently played").font(.headline); ForEach(recent) { t in TrackRow(track: t, detail: "") } }
                    }
                }.padding(16)
            }
            .navigationTitle("Stats")
            .task(id: range) { await load() }
            .task { let n = await m.syncRecentPlays(); if n > 0 { m.say("Added \(n) recent plays to your history") } }
        }
    }

    func genreCounts() -> [(String, Int)] {
        var c: [String: Int] = [:]
        for a in artists { for x in a.2 { c[x, default: 0] += 1 } }
        return Array(c.sorted { $0.value > $1.value }.prefix(10)).map { ($0.key, $0.value) }
    }

    func load() async {
        do {
            let t = try await m.api.send("GET", "/me/top/tracks", query: ["limit": "50", "time_range": range])
            tracks = ((t["items"] as? [[String: Any]]) ?? []).compactMap { parseTrack($0) }
            let a = try await m.api.send("GET", "/me/top/artists", query: ["limit": "50", "time_range": range])
            artists = ((a["items"] as? [[String: Any]]) ?? []).map { o in
                let imgs = o["images"] as? [[String: Any]]
                return ((o["name"] as? String) ?? "", imgs?.last?["url"] as? String, (o["genres"] as? [String]) ?? [])
            }
            if recent.isEmpty {
                let r = try await m.api.send("GET", "/me/player/recently-played", query: ["limit": "20"])
                recent = ((r["items"] as? [[String: Any]]) ?? []).compactMap { ($0["track"] as? [String: Any]).flatMap { parseTrack($0) } }
            }
        } catch { m.errorText = error.localizedDescription }
    }
}
