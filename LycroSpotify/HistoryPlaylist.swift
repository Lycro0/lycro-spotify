import SwiftUI

struct HistoryFilter {
    enum Order: String, CaseIterable, Identifiable {
        case mostPlayed = "Most played", leastPlayed = "Least played", firstOld = "First heard (oldest)", firstNew = "First heard (newest)", lastOld = "Longest unheard", lastNew = "Heard most recently", random = "Random"
        var id: String { rawValue }
    }
    var minPlays = 1
    var maxPlays = 0            // 0 = no limit
    var firstFrom = 0           // year, 0 = any
    var firstTo = 0
    var lastFrom = 0
    var lastTo = 0
    var minMinutes = 0
    var artist = ""
    var mergeVersions = true
    var order: Order = .mostPlayed
    var limit = 100             // 0 = no limit

    static func year(_ epoch: Int) -> Int { Calendar(identifier: .gregorian).dateComponents(in: TimeZone(identifier: "UTC")!, from: Date(timeIntervalSince1970: TimeInterval(epoch))).year ?? 0 }

    func run(_ h: HistoryIndex) -> [HistoryEntry] {
        let q = artist.trimmingCharacters(in: .whitespaces).lowercased()
        var list = h.entries.filter { e in
            let s = e.s
            if s.plays < minPlays { return false }
            if maxPlays > 0 && s.plays > maxPlays { return false }
            if minMinutes > 0 && s.ms < minMinutes * 60000 { return false }
            let fy = Self.year(s.first), ly = Self.year(s.last)
            if firstFrom > 0 && fy < firstFrom { return false }
            if firstTo > 0 && fy > firstTo { return false }
            if lastFrom > 0 && ly < lastFrom { return false }
            if lastTo > 0 && ly > lastTo { return false }
            if !q.isEmpty && !e.key.lowercased().contains(q) { return false }
            return true
        }
        if mergeVersions {
            var best: [String: HistoryEntry] = [:]
            for e in list { if let o = best[e.key], o.s.plays >= e.s.plays { continue }; best[e.key] = e }
            list = Array(best.values)
        }
        switch order {
        case .mostPlayed: list.sort { ($0.s.plays, $0.s.ms) > ($1.s.plays, $1.s.ms) }
        case .leastPlayed: list.sort { $0.s.plays < $1.s.plays }
        case .firstOld: list.sort { $0.s.first < $1.s.first }
        case .firstNew: list.sort { $0.s.first > $1.s.first }
        case .lastOld: list.sort { $0.s.last < $1.s.last }
        case .lastNew: list.sort { $0.s.last > $1.s.last }
        case .random: list.shuffle()
        }
        if limit > 0 { list = Array(list.prefix(limit)) }
        return list
    }
}

struct HistoryPlaylistSheet: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) var dismiss
    @State private var f = HistoryFilter()
    @State private var name = "My listening history"
    let limits = [25, 50, 100, 200, 500, 1000, 0]

    var years: [Int] {
        guard let h = m.enrich.history, h.tracks > 0 else { return [] }
        return Array(HistoryFilter.year(h.first)...HistoryFilter.year(h.last))
    }
    func yearPicker(_ t: String, _ b: Binding<Int>) -> some View {
        HStack {
            Text(t)
            Spacer()
            Picker(t, selection: b) { Text("Any").tag(0); ForEach(years, id: \.self) { Text(String($0)).tag($0) } }.pickerStyle(.menu)
        }
    }
    var body: some View {
        SheetFrame(title: "Playlist from my history") {
            if let h = m.enrich.history {
                let result = f.run(h)
                Text("Build a playlist from your own listening. \(h.tracks) songs in your history.").font(.footnote).foregroundStyle(m.theme.sub)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        preset("Heavy rotation", "flame") { f = HistoryFilter(minPlays: 20, order: .mostPlayed, limit: 100); name = "Heavy rotation" }
                        preset("Forgotten favourites", "clock.arrow.circlepath") {
                            let y = HistoryFilter.year(h.last)
                            f = HistoryFilter(minPlays: 10, lastTo: y - 1, order: .mostPlayed, limit: 100); name = "Forgotten favourites"
                        }
                        preset("Played once", "1.circle") { f = HistoryFilter(minPlays: 1, maxPlays: 1, order: .random, limit: 100); name = "Played once" }
                        preset("Discovered recently", "sparkle") {
                            let y = HistoryFilter.year(h.last)
                            f = HistoryFilter(minPlays: 3, firstFrom: y, order: .mostPlayed, limit: 100); name = "Discovered in \(y)"
                        }
                        preset("Time capsule", "hourglass") {
                            let y = HistoryFilter.year(h.first)
                            f = HistoryFilter(minPlays: 2, firstTo: y + 1, order: .mostPlayed, limit: 100); name = "Time capsule"
                        }
                    }
                }
                Card {
                    Stepper("At least \(f.minPlays) plays", value: $f.minPlays, in: 1...2000)
                    Stepper(f.maxPlays == 0 ? "No maximum plays" : "At most \(f.maxPlays) plays", value: $f.maxPlays, in: 0...5000)
                    Stepper(f.minMinutes == 0 ? "Any time listened" : "At least \(f.minMinutes) min listened", value: $f.minMinutes, in: 0...5000, step: 5)
                }
                Card {
                    yearPicker("First heard from", $f.firstFrom)
                    yearPicker("First heard until", $f.firstTo)
                    yearPicker("Last heard from", $f.lastFrom)
                    yearPicker("Last heard until", $f.lastTo)
                }
                Card {
                    TextField("Artist or song contains…", text: $f.artist).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(10).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    Toggle("Merge different versions of a song", isOn: $f.mergeVersions)
                    HStack {
                        Text("Order"); Spacer()
                        Picker("Order", selection: $f.order) { ForEach(HistoryFilter.Order.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.menu)
                    }
                    HStack {
                        Text("Max songs"); Spacer()
                        Picker("Max songs", selection: $f.limit) { ForEach(limits, id: \.self) { Text($0 == 0 ? "No limit" : String($0)).tag($0) } }.pickerStyle(.menu)
                    }
                }
                TextField("Playlist name", text: $name).padding(12).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                Text("\(result.count) songs match").font(.subheadline.weight(.semibold))
                Button {
                    let uris = result.map { $0.uri }, n = name
                    dismiss()
                    m.run("Creating playlist…") {
                        _ = try await m.createPlaylist(name: n, desc: "Built from my listening history. Made with Lycro Spotify", uris: uris)
                        await m.refreshPlaylists()
                        return "Created “\(n)” with \(uris.count) songs"
                    }
                } label: { GlassLabel(title: "Create playlist", icon: "plus.circle.fill") }.disabled(result.isEmpty)
                Text("Only plays of 30 s or more count. Songs are added as the exact release you listened to.").font(.caption).foregroundStyle(m.theme.sub)
            } else {
                Text("Import your Spotify data export in Settings first.").font(.footnote).foregroundStyle(m.theme.sub)
            }
        }
    }
    func preset(_ t: String, _ icon: String, _ apply: @escaping () -> Void) -> some View {
        Button(action: apply) { Label(t, systemImage: icon).font(.caption.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 7).background(Color.white.opacity(0.1), in: Capsule()) }
    }
}
