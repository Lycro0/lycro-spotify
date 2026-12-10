import Foundation

enum Tools {
    static let keyNames = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]
    static func keyName(_ f: AF) -> String {
        guard f.key >= 0 && f.key < 12 else { return "–" }
        return keyNames[f.key] + (f.mode == 1 ? " major" : " minor")
    }

    // MARK: sorting
    static func sort(_ tracks: [Track], levels: [SortLevel], e: Enrichment) -> [Track] {
        var hs: [UUID: PlayStat] = [:]
        if levels.contains(where: { $0.key.needsHistory }), let h = e.history {
            for t in tracks { if let s = h.stat(for: t) { hs[t.id] = s } }
        }
        func text(_ t: Track, _ k: SortKey) -> String? {
            switch k {
            case .dateAdded: return t.addedAt.isEmpty ? nil : t.addedAt
            case .releaseDate: return t.releaseDate.isEmpty ? nil : t.releaseDate
            case .title: return t.name.lowercased()
            case .artist: return t.primaryArtist.lowercased()
            case .album: return t.album.lowercased()
            case .genre: return e.genres[t.artistIds.first ?? ""]?.first
            default: return nil
            }
        }
        func num(_ t: Track, _ k: SortKey) -> Double? {
            let f = e.af[t.tid]
            switch k {
            case .firstListened: return hs[t.id].map { Double($0.first) }
            case .lastListened: return hs[t.id].map { Double($0.last) }
            case .playCount: return hs[t.id].map { Double($0.plays) }
            case .timeListened: return hs[t.id].map { Double($0.ms) }
            case .duration: return Double(t.durationMs)
            case .popularity: return e.pop[t.tid].map(Double.init)
            case .explicit: return t.explicit ? 1 : 0
            case .tempo: return f?.tempo
            case .energy: return f?.energy
            case .danceability: return f?.danceability
            case .valence: return f?.valence
            case .acousticness: return f?.acousticness
            case .instrumentalness: return f?.instrumentalness
            case .speechiness: return f?.speechiness
            case .liveness: return f?.liveness
            case .loudness: return f?.loudness
            case .key:
                guard let f = f, f.key >= 0 else { return nil }
                return Double(f.key * 2 + (1 - f.mode))
            default: return nil
            }
        }
        let indexed = Array(tracks.enumerated())
        let sorted = indexed.sorted { a, b in
            for lv in levels {
                if lv.key.isText {
                    let x = text(a.element, lv.key), y = text(b.element, lv.key)
                    if x == y { continue }
                    guard let xx = x else { return false }
                    guard let yy = y else { return true }
                    return lv.ascending ? xx < yy : xx > yy
                } else {
                    let x = num(a.element, lv.key), y = num(b.element, lv.key)
                    if x == nil && y == nil && lv.key.needsHistory {
                        // songs missing from the streaming history: keep them in the order they were added
                        let da = a.element.addedAt, db = b.element.addedAt
                        if da != db && !da.isEmpty && !db.isEmpty { return da < db }
                        continue
                    }
                    if x == y { continue }
                    guard let xx = x else { return false }
                    guard let yy = y else { return true }
                    return lv.ascending ? xx < yy : xx > yy
                }
            }
            return a.offset < b.offset
        }
        return sorted.map { $0.element }
    }

    // MARK: duplicates
    enum DupMode: String, CaseIterable, Identifiable {
        case exact = "Exact same track", sameSong = "Same song (remasters, versions)"
        var id: String { rawValue }
    }
    static func normalizedTitle(_ s: String) -> String {
        var t = s.lowercased()
        let patterns = [
            "\\([^)]*\\)", "\\[[^\\]]*\\]",
            "\\s-\\s.*(remaster|version|mono|stereo|edit|live|mix|deluxe|anniversary|bonus|single|radio|explicit|clean).*$",
            "[^\\p{L}\\p{N} ]"
        ]
        for p in patterns { t = t.replacingOccurrences(of: p, with: " ", options: .regularExpression) }
        return t.split(separator: " ").joined(separator: " ")
    }
    static func dedupe(_ tracks: [Track], mode: DupMode) -> (kept: [Track], removed: [Track]) {
        var seen = Set<String>()
        var kept: [Track] = [], removed: [Track] = []
        for t in tracks {
            let key = mode == .exact ? t.uri : normalizedTitle(t.name) + "|" + normalizedTitle(t.primaryArtist)
            if seen.contains(key) { removed.append(t) } else { seen.insert(key); kept.append(t) }
        }
        return (kept, removed)
    }

    // MARK: shuffle
    static func shuffle(_ tracks: [Track], spreadArtists: Bool) -> [Track] {
        var pool = tracks.shuffled()
        guard spreadArtists else { return pool }
        var out: [Track] = []
        while !pool.isEmpty {
            let last = out.last?.primaryArtist
            let idx = pool.firstIndex(where: { $0.primaryArtist != last }) ?? 0
            out.append(pool.remove(at: idx))
        }
        return out
    }

    // MARK: filter
    static func filter(_ tracks: [Track], _ c: Criteria, e: Enrichment) -> [Track] {
        tracks.filter { t in
            if c.explicitMode == 1 && !t.explicit { return false }
            if c.explicitMode == 2 && t.explicit { return false }
            if !c.text.isEmpty {
                let q = c.text.lowercased()
                if !(t.name.lowercased().contains(q) || t.artistLine.lowercased().contains(q) || t.album.lowercased().contains(q)) { return false }
            }
            if !c.decades.isEmpty && !c.decades.contains(t.decade) { return false }
            if !c.genres.isEmpty {
                let g = Set(t.artistIds.flatMap { e.genres[$0] ?? [] })
                if g.isDisjoint(with: c.genres) { return false }
            }
            if c.usesFeatures {
                guard let f = e.af[t.tid] else { return false }
                if f.tempo < c.bpmLo || f.tempo > c.bpmHi { return false }
                if f.energy < c.energyLo || f.energy > c.energyHi { return false }
                if f.danceability < c.danceLo || f.danceability > c.danceHi { return false }
                if f.valence < c.valenceLo || f.valence > c.valenceHi { return false }
                if !c.keys.isEmpty && !c.keys.contains(f.key) { return false }
                if !c.moods.isEmpty && !c.moods.contains(Mood.of(f)) { return false }
            }
            return true
        }
    }

    // MARK: split
    enum SplitBy: String, CaseIterable, Identifiable {
        case decade = "Decade", key = "Key", genre = "Main genre", mood = "Mood", artist = "Artist"
        var id: String { rawValue }
    }
    static func split(_ tracks: [Track], by: SplitBy, e: Enrichment, minSize: Int) -> [(String, [Track])] {
        var groups: [String: [Track]] = [:]
        for t in tracks {
            let name: String?
            switch by {
            case .decade: name = t.decade
            case .artist: name = t.primaryArtist
            case .genre: name = e.genres[t.artistIds.first ?? ""]?.first?.capitalized
            case .key: name = e.af[t.tid].map { keyName($0) }
            case .mood: name = e.af[t.tid].map { Mood.of($0).rawValue }
            }
            if let n = name, n != "–" { groups[n, default: []].append(t) }
        }
        return groups.filter { $0.value.count >= minSize }.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    // MARK: set operations
    static func union(_ lists: [[Track]], dedupe d: Bool) -> [Track] {
        let all = lists.flatMap { $0 }
        return d ? dedupe(all, mode: .exact).kept : all
    }
    static func intersection(_ a: [Track], _ b: [Track]) -> [Track] {
        let s = Set(b.map { $0.uri }); return dedupe(a.filter { s.contains($0.uri) }, mode: .exact).kept
    }
    static func difference(_ a: [Track], _ b: [Track]) -> [Track] {
        let s = Set(b.map { $0.uri }); return a.filter { !s.contains($0.uri) }
    }

    // MARK: analysis
    struct Analysis {
        var count = 0, minutes = 0
        var avg: [String: Double] = [:]
        var genres: [(String, Int)] = []
        var decades: [(String, Int)] = []
        var moods: [(String, Int)] = []
        var artists: [(String, Int)] = []
        var explicitPct = 0
    }
    static func analyze(_ tracks: [Track], e: Enrichment) -> Analysis {
        var a = Analysis()
        a.count = tracks.count
        a.minutes = tracks.reduce(0) { $0 + $1.durationMs } / 60000
        a.explicitPct = tracks.isEmpty ? 0 : tracks.filter { $0.explicit }.count * 100 / tracks.count
        func top(_ d: [String: Int], _ n: Int) -> [(String, Int)] { Array(d.sorted { $0.value > $1.value }.prefix(n)).map { ($0.key, $0.value) } }
        var g: [String: Int] = [:], dec: [String: Int] = [:], mo: [String: Int] = [:], ar: [String: Int] = [:]
        var sums: [String: Double] = [:], n = 0.0
        for t in tracks {
            dec[t.decade, default: 0] += 1
            ar[t.primaryArtist, default: 0] += 1
            for x in Set(t.artistIds.flatMap { e.genres[$0] ?? [] }) { g[x, default: 0] += 1 }
            if let f = e.af[t.tid] {
                n += 1
                mo[Mood.of(f).rawValue, default: 0] += 1
                sums["Tempo", default: 0] += f.tempo; sums["Energy", default: 0] += f.energy
                sums["Danceability", default: 0] += f.danceability; sums["Mood", default: 0] += f.valence
                sums["Acoustic", default: 0] += f.acousticness; sums["Loudness", default: 0] += f.loudness
            }
        }
        if n > 0 { for (k, v) in sums { a.avg[k] = v / n } }
        a.genres = top(g, 10); a.decades = dec.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        a.moods = top(mo, 8); a.artists = top(ar, 10)
        return a
    }

    // MARK: mood text → targets
    static func targets(forMood text: String) -> [String: Double] {
        let t = text.lowercased()
        var r: [String: Double] = [:]
        func has(_ w: [String]) -> Bool { w.contains { t.contains($0) } }
        if has(["happy", "joy", "good", "sunny", "summer", "feel good"]) { r["valence"] = 0.85; r["energy"] = 0.7 }
        if has(["sad", "cry", "heartbreak", "lonely", "melanch", "rain"]) { r["valence"] = 0.15; r["energy"] = 0.3 }
        if has(["chill", "relax", "calm", "sleep", "study", "focus", "lofi"]) { r["energy"] = 0.25; r["acousticness"] = 0.6 }
        if has(["workout", "gym", "run", "pump", "hype", "energy"]) { r["energy"] = 0.9; r["tempo"] = 150 }
        if has(["party", "dance", "club"]) { r["danceability"] = 0.85; r["energy"] = 0.8 }
        if has(["angry", "rage", "mad", "aggressive"]) { r["energy"] = 0.95; r["valence"] = 0.2 }
        if has(["romantic", "love", "date"]) { r["valence"] = 0.5; r["acousticness"] = 0.5; r["energy"] = 0.4 }
        if has(["road trip", "drive", "driving"]) { r["energy"] = 0.7; r["valence"] = 0.7 }
        return r
    }

    // MARK: CSV
    static func csv(_ tracks: [Track], e: Enrichment) -> String {
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        var rows = ["Track,Artists,Album,Release date,Added at,Duration (ms),Explicit,Popularity,Genres,Tempo,Key,Energy,Danceability,Valence,Acousticness,Instrumentalness,Speechiness,Liveness,Loudness,Mood,First listened,Last listened,Plays,URI"]
        for t in tracks {
            let f = e.af[t.tid]
            let hs = e.history?.stat(for: t)
            let g = Set(t.artistIds.flatMap { e.genres[$0] ?? [] }).sorted().joined(separator: "; ")
            let cols: [String] = [
                q(t.name), q(t.artistLine), q(t.album), t.releaseDate, t.addedAt, String(t.durationMs), t.explicit ? "yes" : "no",
                e.pop[t.tid].map(String.init) ?? "", q(g),
                f.map { String(format: "%.1f", $0.tempo) } ?? "", f.map(keyName) ?? "",
                f.map { String(format: "%.3f", $0.energy) } ?? "", f.map { String(format: "%.3f", $0.danceability) } ?? "",
                f.map { String(format: "%.3f", $0.valence) } ?? "", f.map { String(format: "%.3f", $0.acousticness) } ?? "",
                f.map { String(format: "%.3f", $0.instrumentalness) } ?? "", f.map { String(format: "%.3f", $0.speechiness) } ?? "",
                f.map { String(format: "%.3f", $0.liveness) } ?? "", f.map { String(format: "%.1f", $0.loudness) } ?? "",
                f.map { q(Mood.of($0).rawValue) } ?? "",
                hs.map { HistoryIndex.day($0.first) } ?? "", hs.map { HistoryIndex.day($0.last) } ?? "", hs.map { String($0.plays) } ?? "", t.uri
            ]
            rows.append(cols.joined(separator: ","))
        }
        return rows.joined(separator: "\n")
    }
}
