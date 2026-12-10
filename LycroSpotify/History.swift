import Foundation
import Compression

struct PlayStat { var first: Int; var last: Int; var plays: Int; var ms: Int }

struct HistoryEntry { var uri: String; var key: String; var s: PlayStat; var months: [Int: Int] = [:] }

struct StoredHistory: Codable {
    var v = 1
    var importedAt: Double
    var plays: Int
    var uris: [String]
    var keys: [String]
    var nums: [Int]
    /// Optional: per song, `n` then `n` pairs of (month index, plays that month). Month index = year*12 + month-1.
    var mp: [Int]? = nil
}

/// Compact per-song listening stats built from a Spotify data export.
struct HistoryIndex {
    var byUri: [String: PlayStat] = [:]
    var byName: [String: PlayStat] = [:]
    var entries: [HistoryEntry] = []
    var totalPlays = 0
    var tracks = 0
    var first = 0
    var last = 0
    var importedAt = Date()

    static func nameKey(_ title: String, _ artist: String) -> String {
        Tools.normalizedTitle(title) + "|" + Tools.normalizedTitle(artist)
    }

    /// Exact track match first, then the same song under another release (matched by title + artist).
    func stat(for t: Track) -> PlayStat? {
        let u = byUri[t.uri]
        let n = byName[HistoryIndex.nameKey(t.name, t.primaryArtist)]
        switch (u, n) {
        case (nil, nil): return nil
        case (let a?, nil): return a
        case (nil, let b?): return b
        case (let a?, let b?):
            return PlayStat(first: min(a.first, b.first), last: max(a.last, b.last), plays: max(a.plays, b.plays), ms: max(a.ms, b.ms))
        }
    }

    /// Months since year 0 (year*12 + month-1) for a unix time, UTC.
    static func monthIndex(_ epoch: Int) -> Int {
        let days = Int((Double(epoch) / 86400).rounded(.down)) + 719468
        let era = (days >= 0 ? days : days - 146096) / 146097
        let doe = days - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        return y * 12 + (m - 1)
    }
    var hasMonths: Bool { entries.contains { !$0.months.isEmpty } }

    static func make(uris: [String], keys: [String], nums: [Int], plays: Int, imported: Date, mp: [Int]? = nil) -> HistoryIndex {
        var h = HistoryIndex()
        var cursor = 0
        guard nums.count == uris.count * 4, keys.count == uris.count else { return h }
        h.totalPlays = plays; h.importedAt = imported; h.tracks = uris.count
        h.first = Int.max; h.last = 0
        for i in 0..<uris.count {
            let s = PlayStat(first: nums[i * 4], last: nums[i * 4 + 1], plays: nums[i * 4 + 2], ms: nums[i * 4 + 3])
            var months: [Int: Int] = [:]
            if let mp = mp, cursor < mp.count {
                let n = mp[cursor]; cursor += 1
                for _ in 0..<n where cursor + 1 < mp.count { months[mp[cursor]] = mp[cursor + 1]; cursor += 2 }
            }
            if !uris[i].isEmpty { h.byUri[uris[i]] = s; h.entries.append(HistoryEntry(uri: uris[i], key: keys[i], s: s, months: months)) }
            if var o = h.byName[keys[i]] {
                o.first = min(o.first, s.first); o.last = max(o.last, s.last); o.plays += s.plays; o.ms += s.ms
                h.byName[keys[i]] = o
            } else { h.byName[keys[i]] = s }
            h.first = min(h.first, s.first); h.last = max(h.last, s.last)
        }
        if uris.isEmpty { h.first = 0 }
        return h
    }

    /// Adds one play (e.g. from the live account) to the in-memory index.
    mutating func add(uri: String, key: String, epoch: Int, ms: Int) {
        func bump(_ s: PlayStat?) -> PlayStat {
            guard var s = s else { return PlayStat(first: epoch, last: epoch, plays: 1, ms: ms) }
            s.first = min(s.first, epoch); s.last = max(s.last, epoch); s.plays += 1; s.ms += ms
            return s
        }
        let isNew = byUri[uri] == nil
        byUri[uri] = bump(byUri[uri])
        byName[key] = bump(byName[key])
        let mi = HistoryIndex.monthIndex(epoch)
        if let i = entries.firstIndex(where: { $0.uri == uri }) { entries[i].s = byUri[uri]!; entries[i].months[mi, default: 0] += 1 }
        else { entries.append(HistoryEntry(uri: uri, key: key, s: byUri[uri]!, months: [mi: 1])) }
        if isNew { tracks += 1 }
        totalPlays += 1; last = max(last, epoch)
        if first == 0 || first == Int.max { first = epoch }
    }
    func stored() -> StoredHistory {
        StoredHistory(importedAt: importedAt.timeIntervalSince1970, plays: totalPlays, uris: entries.map { $0.uri }, keys: entries.map { $0.key },
                      nums: entries.flatMap { [$0.s.first, $0.s.last, $0.s.plays, $0.s.ms] },
                      mp: hasMonths ? entries.flatMap { e -> [Int] in [e.months.count] + e.months.sorted { $0.key < $1.key }.flatMap { [$0.key, $0.value] } } : nil)
    }

    static func day(_ epoch: Int) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"; f.timeZone = TimeZone(identifier: "UTC"); f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(epoch)))
    }
    static func duration(_ ms: Int) -> String {
        let m = ms / 60000
        return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m"
    }
}

private struct RawPlay: Decodable {
    var ts: String?
    var ms_played: Int?
    var spotify_track_uri: String?
    var master_metadata_track_name: String?
    var master_metadata_album_artist_name: String?
    // older "account data" export
    var endTime: String?
    var artistName: String?
    var trackName: String?
    var msPlayed: Int?
}

enum HistoryImporter {
    /// "2017-04-08T08:40:47Z" or "2024-01-05 18:22" → unix seconds (UTC).
    static func epoch(_ s: String) -> Int? {
        let b = Array(s.utf8)
        func n(_ a: Int, _ l: Int) -> Int? {
            guard a + l <= b.count else { return nil }
            var v = 0
            for i in a..<(a + l) { let c = Int(b[i]) - 48; if c < 0 || c > 9 { return nil }; v = v * 10 + c }
            return v
        }
        guard let y = n(0, 4), let mo = n(5, 2), let d = n(8, 2), let h = n(11, 2), let mi = n(14, 2) else { return nil }
        let sec = n(17, 2) ?? 0
        let yy = mo <= 2 ? y - 1 : y
        let era = yy / 400
        let yoe = yy - era * 400
        let mp = (mo + 9) % 12
        let doy = (153 * mp + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let days = era * 146097 + doe - 719468
        return days * 86400 + h * 3600 + mi * 60 + sec
    }

    private struct Acc { var key: String; var stat: PlayStat; var months: [Int: Int] = [:] }

    /// Reads zip / json files, keeps only plays of 30 s or more, and aggregates per song.
    /// IP addresses, devices and countries in the export are never read into the result.
    static func build(urls: [URL], log: (String) -> Void = { _ in }) throws -> (HistoryIndex, StoredHistory) {
        var acc: [String: Acc] = [:]
        var total = 0
        var files = 0
        let dec = JSONDecoder()

        func feed(_ data: Data) throws {
            let plays = try dec.decode([RawPlay].self, from: data)
            for p in plays {
                let ms = p.ms_played ?? p.msPlayed ?? 0
                guard ms >= 30000 else { continue }
                let name = p.master_metadata_track_name ?? p.trackName
                let artist = p.master_metadata_album_artist_name ?? p.artistName
                let uri = p.spotify_track_uri ?? ""
                guard let name, !name.isEmpty else { continue }
                guard let t = epoch(p.ts ?? p.endTime ?? "") else { continue }
                let id = uri.isEmpty ? "n:" + name.lowercased() + "|" + (artist ?? "").lowercased() : uri
                if var a = acc[id] {
                    a.stat.first = min(a.stat.first, t); a.stat.last = max(a.stat.last, t)
                    a.stat.plays += 1; a.stat.ms += ms
                    a.months[HistoryIndex.monthIndex(t), default: 0] += 1
                    acc[id] = a
                } else {
                    acc[id] = Acc(key: HistoryIndex.nameKey(name, artist ?? ""), stat: PlayStat(first: t, last: t, plays: 1, ms: ms), months: [HistoryIndex.monthIndex(t): 1])
                }
                total += 1
            }
        }

        for u in urls {
            let ok = u.startAccessingSecurityScopedResource()
            defer { if ok { u.stopAccessingSecurityScopedResource() } }
            let d = try Data(contentsOf: u, options: .alwaysMapped)
            log("Opened \(u.lastPathComponent) (\(d.count / 1_000_000) MB)")
            if u.pathExtension.lowercased() == "zip" {
                let all = try Zip.entries(d)
                log("Zip has \(all.count) entries")
                for e in all {
                    let base = (e.name as NSString).lastPathComponent
                    guard base.hasSuffix(".json"), base.contains("Streaming"), !base.contains("Video") else { continue }
                    try feed(try Zip.extract(d, e))
                    files += 1
                    log("Read \(base) (\(total) plays so far)")
                }
            } else {
                try feed(d)
                files += 1
            }
        }
        guard files > 0, !acc.isEmpty else {
            throw APIError(status: 0, body: "No listening history found. Use Spotify's “Extended streaming history” export (Account → Privacy → Download your data).")
        }
        var uris: [String] = [], keys: [String] = [], nums: [Int] = [], mp: [Int] = []
        for (id, a) in acc {
            mp.append(a.months.count); for (m, c) in a.months.sorted(by: { $0.key < $1.key }) { mp += [m, c] }
            uris.append(id.hasPrefix("n:") ? "" : id)
            keys.append(a.key)
            nums += [a.stat.first, a.stat.last, a.stat.plays, a.stat.ms]
        }
        let now = Date()
        let idx = HistoryIndex.make(uris: uris, keys: keys, nums: nums, plays: total, imported: now, mp: mp)
        return (idx, StoredHistory(importedAt: now.timeIntervalSince1970, plays: total, uris: uris, keys: keys, nums: nums, mp: mp))
    }
}

// MARK: - Minimal ZIP reader (stored + deflate), no third-party code
struct ZipEntry { let name: String; let method: Int; let compSize: Int; let size: Int; let offset: Int }

enum Zip {
    static func entries(_ d: Data) throws -> [ZipEntry] {
        let n = d.count
        func u16(_ o: Int) -> Int { Int(d[d.startIndex + o]) | (Int(d[d.startIndex + o + 1]) << 8) }
        func u32(_ o: Int) -> Int { u16(o) | (u16(o + 2) << 16) }
        guard n > 22 else { throw APIError(status: 0, body: "That file isn't a valid zip.") }
        var i = n - 22
        let lowest = max(0, n - 22 - 65535)
        while i >= lowest && u32(i) != 0x06054b50 { i -= 1 }
        guard i >= lowest else { throw APIError(status: 0, body: "That file isn't a valid zip.") }
        let count = u16(i + 10)
        var p = u32(i + 16)
        var out: [ZipEntry] = []
        for _ in 0..<count {
            guard p + 46 <= n, u32(p) == 0x02014b50 else { break }
            let method = u16(p + 10), comp = u32(p + 20), size = u32(p + 24)
            let nl = u16(p + 28), el = u16(p + 30), cl = u16(p + 32), off = u32(p + 42)
            guard p + 46 + nl <= n else { break }
            let nameData = d.subdata(in: (d.startIndex + p + 46)..<(d.startIndex + p + 46 + nl))
            out.append(ZipEntry(name: String(decoding: nameData, as: UTF8.self), method: method, compSize: comp, size: size, offset: off))
            p += 46 + nl + el + cl
        }
        return out
    }

    static func extract(_ d: Data, _ e: ZipEntry) throws -> Data {
        func u16(_ o: Int) -> Int { Int(d[d.startIndex + o]) | (Int(d[d.startIndex + o + 1]) << 8) }
        guard e.offset + 30 <= d.count else { throw APIError(status: 0, body: "Corrupt zip.") }
        let start = e.offset + 30 + u16(e.offset + 26) + u16(e.offset + 28)
        guard start + e.compSize <= d.count else { throw APIError(status: 0, body: "Corrupt zip.") }
        let src = d.subdata(in: (d.startIndex + start)..<(d.startIndex + start + e.compSize))
        if e.method == 0 { return src }
        guard e.method == 8 else { throw APIError(status: 0, body: "Unsupported zip compression.") }
        if e.size == 0 { return Data() }
        var dst = [UInt8](repeating: 0, count: e.size)
        let written: Int = src.withUnsafeBytes { (sp: UnsafeRawBufferPointer) -> Int in
            dst.withUnsafeMutableBufferPointer { dp -> Int in
                guard let sb = sp.bindMemory(to: UInt8.self).baseAddress, let db = dp.baseAddress else { return 0 }
                return compression_decode_buffer(db, e.size, sb, e.compSize, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == e.size else { throw APIError(status: 0, body: "Couldn't unzip \(e.name).") }
        return Data(dst)
    }
}
