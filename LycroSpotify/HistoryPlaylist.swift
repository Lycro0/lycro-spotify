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
    var periodFrom = 0          // month index (year*12+month-1); 0 = no period
    var periodTo = 0
    var periodOn: Bool { periodFrom > 0 && periodTo >= periodFrom }

    static func year(_ epoch: Int) -> Int { Calendar(identifier: .gregorian).dateComponents(in: TimeZone(identifier: "UTC")!, from: Date(timeIntervalSince1970: TimeInterval(epoch))).year ?? 0 }

    func run(_ h: HistoryIndex) -> [HistoryEntry] {
        let q = artist.trimmingCharacters(in: .whitespaces).lowercased()
        // plays that fall inside the chosen period (or all plays when no period is set)
        func inPeriod(_ e: HistoryEntry) -> Int {
            guard periodOn else { return e.s.plays }
            return e.months.reduce(0) { $0 + (($1.key >= periodFrom && $1.key <= periodTo) ? $1.value : 0) }
        }
        var list: [HistoryEntry] = []
        for e in h.entries {
            var e = e
            let p = inPeriod(e)
            if periodOn && p == 0 { continue }
            e.s.plays = p
            let s = e.s
            if s.plays < minPlays { continue }
            if maxPlays > 0 && s.plays > maxPlays { continue }
            if minMinutes > 0 && !periodOn && s.ms < minMinutes * 60000 { continue }
            let fy = Self.year(s.first), ly = Self.year(s.last)
            if firstFrom > 0 && fy < firstFrom { continue }
            if firstTo > 0 && fy > firstTo { continue }
            if lastFrom > 0 && ly < lastFrom { continue }
            if lastTo > 0 && ly > lastTo { continue }
            if !q.isEmpty && !e.key.lowercased().contains(q) { continue }
            list.append(e)
        }
        if mergeVersions {
            var best: [String: HistoryEntry] = [:]
            var sum: [String: Int] = [:]
            for e in list {
                sum[e.key, default: 0] += e.s.plays
                if let o = best[e.key], o.s.plays >= e.s.plays { continue }
                best[e.key] = e
            }
            list = best.map { var e = $0.value; e.s.plays = sum[$0.key] ?? e.s.plays; return e }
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
                periodCard(h)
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
    static let monthNames = Calendar(identifier: .gregorian).monthSymbols
    func monthLabel(_ mi: Int) -> String { "\(Self.monthNames[mi % 12]) \(mi / 12)" }
    func monthPicker(_ title: String, _ b: Binding<Int>, _ all: [Int]) -> some View {
        HStack {
            Text(title); Spacer()
            Picker(title, selection: b) { ForEach(all, id: \.self) { Text(monthLabel($0)).tag($0) } }.pickerStyle(.menu)
        }
    }
    @ViewBuilder func periodCard(_ h: HistoryIndex) -> some View {
        if h.hasMonths {
            let lo = HistoryIndex.monthIndex(h.first), hi = HistoryIndex.monthIndex(h.last)
            let all = Array(lo...hi)
            Card {
                Toggle("Only count plays in a time period", isOn: Binding(get: { f.periodOn }, set: { on in
                    if on { f.periodFrom = max(lo, hi - 11); f.periodTo = hi } else { f.periodFrom = 0; f.periodTo = 0 }
                }))
                if f.periodOn {
                    monthPicker("From", $f.periodFrom, all)
                    monthPicker("To", $f.periodTo, all)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            chip("Last 3 months") { f.periodFrom = max(lo, hi - 2); f.periodTo = hi }
                            chip("Last 12 months") { f.periodFrom = max(lo, hi - 11); f.periodTo = hi }
                            ForEach(Array(Set(all.map { $0 / 12 })).sorted(by: >), id: \.self) { y in
                                chip(String(y)) { f.periodFrom = max(lo, y * 12); f.periodTo = min(hi, y * 12 + 11); name = "My \(y)" }
                            }
                        }
                    }
                    if f.periodTo < f.periodFrom { Text("“To” is before “From”.").font(.caption).foregroundStyle(.red) }
                }
            }
        } else {
            Card {
                Text("Time periods").font(.headline)
                Text("Import your Spotify zip again (Settings → Listening history → Replace) to unlock “plays during a time period”. Older imports only kept totals.")
                    .font(.footnote).foregroundStyle(m.theme.sub)
            }
        }
    }
    func chip(_ t: String, _ apply: @escaping () -> Void) -> some View {
        Button(action: apply) { Text(t).font(.caption.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 7).background(Color.white.opacity(0.1), in: Capsule()) }
    }
    func preset(_ t: String, _ icon: String, _ apply: @escaping () -> Void) -> some View {
        Button(action: apply) { Label(t, systemImage: icon).font(.caption.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 7).background(Color.white.opacity(0.1), in: Capsule()) }
    }
}
