import SwiftUI

struct HistoryStatsCard: View {
    @EnvironmentObject var m: AppModel
    let h: HistoryIndex

    func title(_ key: String) -> String { String(key.split(separator: "|", omittingEmptySubsequences: false).first ?? "").capitalized }
    func artist(_ key: String) -> String { String(key.split(separator: "|", omittingEmptySubsequences: false).last ?? "").capitalized }

    struct Data {
        var hours: Int; var artistPlays: [String: Int]; var topArtists: [(key: String, value: Int)]
        var byKey: [String: HistoryEntry]; var topSongs: [HistoryEntry]; var years: [(Int, Int)]
    }
    func compute() -> Data {
        let hours = h.entries.reduce(0) { $0 + $1.s.ms } / 3_600_000
        var artistPlays: [String: Int] = [:]
        var byKey: [String: HistoryEntry] = [:]
        for e in h.entries {
            artistPlays[artist(e.key), default: 0] += e.s.plays
            if let o = byKey[e.key] {
                byKey[e.key] = HistoryEntry(uri: o.uri, key: e.key, s: PlayStat(first: min(o.s.first, e.s.first), last: max(o.s.last, e.s.last), plays: o.s.plays + e.s.plays, ms: o.s.ms + e.s.ms))
            } else { byKey[e.key] = e }
        }
        let topArtists = Array(artistPlays.sorted { $0.value > $1.value }.prefix(10)).map { (key: $0.key, value: $0.value) }
        let topSongs = Array(byKey.values.sorted { $0.s.plays > $1.s.plays }.prefix(15))
        let years = Dictionary(grouping: byKey.values, by: { HistoryFilter.year($0.s.first) }).map { ($0.key, $0.value.count) }.sorted { $0.0 < $1.0 }
        return Data(hours: hours, artistPlays: artistPlays, topArtists: topArtists, byKey: byKey, topSongs: topSongs, years: years)
    }
    var body: some View {
        let d = compute()
        let hours = d.hours, artistPlays = d.artistPlays, topArtists = d.topArtists, byKey = d.byKey, topSongs = d.topSongs, years = d.years
        VStack(alignment: .leading, spacing: 14) {
            Text("Your listening history").font(.headline)
            Card {
                HStack {
                    stat("\(h.totalPlays.formatted())", "plays")
                    stat("\(hours.formatted())", "hours")
                    stat("\(byKey.count.formatted())", "songs")
                    stat("\(artistPlays.count.formatted())", "artists")
                }
                Text("\(HistoryIndex.day(h.first)) → \(HistoryIndex.day(h.last)). Recent plays from your account are added automatically when you open this page.")
                    .font(.caption).foregroundStyle(m.theme.sub)
            }
            Card {
                Text("Most played songs").font(.headline)
                ForEach(Array(topSongs.enumerated()), id: \.offset) { i, e in
                    HStack {
                        Text("\(i + 1)").font(.caption.monospacedDigit()).frame(width: 24)
                        VStack(alignment: .leading) { Text(title(e.key)).font(.subheadline.weight(.semibold)).lineLimit(1); Text(artist(e.key)).font(.caption).foregroundStyle(m.theme.sub).lineLimit(1) }
                        Spacer()
                        Text("\(e.s.plays)×").font(.caption.monospacedDigit()).foregroundStyle(m.theme.sub)
                    }
                }
            }
            Card {
                Text("Most played artists").font(.headline)
                ForEach(Array(topArtists.enumerated()), id: \.offset) { _, a in BarRow(label: a.key, value: a.value, maxValue: topArtists.first?.value ?? 1) }
            }
            Card {
                Text("New songs discovered per year").font(.headline)
                ForEach(Array(years.enumerated()), id: \.offset) { _, y in BarRow(label: String(y.0), value: y.1, maxValue: years.map { $0.1 }.max() ?? 1) }
            }
        }
    }
    func stat(_ v: String, _ l: String) -> some View {
        VStack { Text(v).font(.title3.bold().monospacedDigit()).minimumScaleFactor(0.6).lineLimit(1); Text(l).font(.caption).foregroundStyle(m.theme.sub) }.frame(maxWidth: .infinity)
    }
}
