import SwiftUI
import UIKit

extension Array {
    func chunks(_ n: Int) -> [[Element]] {
        stride(from: 0, to: count, by: n).map { Array(self[$0..<Swift.min($0 + n, count)]) }
    }
}

@MainActor final class AppModel: ObservableObject {
    let api = SpotifyAPI()
    private let d = UserDefaults.standard

    // settings
    @Published var clientId: String { didSet { d.set(clientId, forKey: "clientId"); api.clientId = clientId } }
    @Published var haptics: Bool { didSet { d.set(haptics, forKey: "haptics") } }
    @Published var reduceEffects: Bool { didSet { d.set(reduceEffects, forKey: "reduceEffects") } }
    @Published var privatePlaylists: Bool { didSet { d.set(privatePlaylists, forKey: "privatePlaylists") } }

    // state
    @Published var signedIn = false
    @Published var meId = ""
    @Published var meName = ""
    @Published var playlists: [PlaylistInfo] = []
    @Published var enrich = Enrichment()
    @Published var artistTarget: ArtistRef?
    @Published var jobs: [Job] = []
    @Published var queue: [QueuedChange] = [] { didSet { saveQueue() } }
    @TaskLocal static var currentJob: UUID?
    var busy: String? { jobs.first?.title }
    var progress: Double? { jobs.first.flatMap { $0.total > 0 ? min(1, Double($0.done) / Double($0.total)) : nil } }
    @Published var toast: String?
    @Published var errorText: String?
    @Published var importLog = ""
    @Published var accent: RGB { didSet { if let e = try? JSONEncoder().encode(accent) { d.set(e, forKey: "accent") } } }

    var theme: AppTheme { AppTheme(accent) }

    init() {
        clientId = d.string(forKey: "clientId") ?? ""
        haptics = d.object(forKey: "haptics") as? Bool ?? true
        reduceEffects = d.bool(forKey: "reduceEffects")
        privatePlaylists = d.object(forKey: "privatePlaylists") as? Bool ?? true
        if let e = d.data(forKey: "accent"), let c = try? JSONDecoder().decode(RGB.self, from: e) { accent = c } else { accent = AppTheme.fallback }
        api.clientId = clientId
        DocPicker.shared.onLog = { [weak self] s in self?.log(s) }
        loadHistory()
        queue = loadQueue()
        if api.tokens != nil {
            signedIn = true
            Task { await bootstrap() }
        }
    }

    // MARK: helpers
    func buzz(_ ok: Bool = true) {
        guard haptics else { return }
        UINotificationFeedbackGenerator().notificationOccurred(ok ? .success : .error)
    }
    func say(_ s: String) {
        toast = s
        Task { try? await Task.sleep(nanoseconds: 3_000_000_000); if toast == s { toast = nil } }
    }
    /// Runs long work with a busy overlay, reporting success/failure.
    func run(_ title: String, _ work: @escaping () async throws -> String?) {
        hookRateLimit()
        let job = Job(title: title)
        let id = job.id
        jobs.append(job)
        if jobs.count == 1 { LiveProgress.shared.start(title) }
        let t = Task { @MainActor in
            var bg = UIBackgroundTaskIdentifier.invalid
            bg = UIApplication.shared.beginBackgroundTask(withName: "lycro-work-\(id)") { UIApplication.shared.endBackgroundTask(bg); bg = .invalid }
            defer { if bg != .invalid { UIApplication.shared.endBackgroundTask(bg) } }
            await Self.$currentJob.withValue(id) {
                do { if let msg = try await work() { self.say(msg) }; self.buzz(true) }
                catch is CancellationError { self.say("Cancelled") }
                catch let e as URLError where e.code == .cancelled { self.say("Cancelled") }
                catch {
                    if Task.isCancelled { self.say("Cancelled") } else { self.errorText = error.localizedDescription; self.buzz(false) }
                }
            }
            self.jobs.removeAll { $0.id == id }
            if let f = self.jobs.first { LiveProgress.shared.update(f.title, f.done, f.total) } else { LiveProgress.shared.end() }
        }
        if let i = jobs.firstIndex(where: { $0.id == id }) { jobs[i].task = t }
    }
    func cancel(_ id: UUID) { jobs.first(where: { $0.id == id })?.task?.cancel() }
    func hookRateLimit() {
        SpotifyAPI.onPacing = { [weak self] s in Task { @MainActor in self?.setNote("Pacing requests to stay under Spotify's limit (\(s)s)…") } }
        SpotifyAPI.onRateLimit = { [weak self] s in Task { @MainActor in self?.setNote("Spotify is rate limiting, waiting \(s)s…") } }
    }
    func setProgress(_ n: Int, _ t: Int) {
        guard let id = Self.currentJob, let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[i].done = n; jobs[i].total = t
        if i == 0 { LiveProgress.shared.update(jobs[0].title, n, t) }
    }
    func setNote(_ s: String) {
        guard let id = Self.currentJob, let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[i].note = s
    }
    func setAccent(from urlString: String?) {
        guard let s = urlString, let u = URL(string: s) else { return }
        Task { if let c = await CoverColor.dominant(url: u) { accent = c } }
    }

    // MARK: auth
    func signIn() {
        guard !clientId.trimmingCharacters(in: .whitespaces).isEmpty else { errorText = "Paste your Spotify Client ID first."; return }
        clientId = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do { try await api.signIn(); signedIn = true; await bootstrap() }
            catch { if (error as? URLError)?.code != .cancelled && (error as NSError).code != 1 { errorText = error.localizedDescription } }
        }
    }
    func signOut() {
        api.tokens = nil; signedIn = false; playlists = []
        let h = enrich.history
        enrich = Enrichment(); enrich.history = h
    }

    // MARK: listening history (Spotify data export)
    private var historyURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("history.json")
    }
    func loadHistory() {
        let url = historyURL
        Task {
            let idx: HistoryIndex? = await Task.detached(priority: .utility) { () -> HistoryIndex? in
                guard let d = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(StoredHistory.self, from: d) else { return nil }
                return HistoryIndex.make(uris: s.uris, keys: s.keys, nums: s.nums, plays: s.plays, imported: Date(timeIntervalSince1970: s.importedAt), mp: s.mp)
            }.value
            if let idx { self.enrich.history = idx }
        }
    }
    func log(_ s: String) { importLog += (importLog.isEmpty ? "" : "\n") + s }
    func importHistory(_ urls: [URL]) {
        let target = historyURL
        log("Importing…")
        run("Reading your listening history…") {
            let result: HistoryIndex
            do {
                result = try await Task.detached(priority: .userInitiated) { () throws -> HistoryIndex in
                    let r = try HistoryImporter.build(urls: urls, log: { s in Task { @MainActor in self.log(s) } })
                    try JSONEncoder().encode(r.1).write(to: target, options: .atomic)
                    return r.0
                }.value
            } catch {
                self.log("Error: \(error.localizedDescription)")
                throw error
            }
            self.log("Done: \(result.totalPlays) plays, \(result.tracks) songs")
            self.enrich.history = result
            return "Imported \(result.totalPlays) plays of \(result.tracks) songs"
        }
    }
    /// No-file-picker route: history JSON copied from the website ("Copy for iPhone app").
    func importHistoryFromClipboard() {
        log("Reading clipboard…")
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            log("Clipboard is empty.")
            errorText = "The clipboard is empty. On lycro.net/spotify open Settings → Listening history → “Copy for iPhone app”, then try again."
            return
        }
        let target = historyURL
        run("Importing history…") {
            let idx: HistoryIndex
            do {
                idx = try await Task.detached(priority: .userInitiated) { () throws -> HistoryIndex in
                    guard let d = text.data(using: .utf8), let s = try? JSONDecoder().decode(StoredHistory.self, from: d),
                          !s.uris.isEmpty, s.nums.count == s.uris.count * 4, s.keys.count == s.uris.count else {
                        throw APIError(status: 0, body: "The clipboard doesn't contain Lycro history data. Copy it again from the website.")
                    }
                    try d.write(to: target, options: .atomic)
                    return HistoryIndex.make(uris: s.uris, keys: s.keys, nums: s.nums, plays: s.plays, imported: Date(timeIntervalSince1970: s.importedAt), mp: s.mp)
                }.value
            } catch {
                self.log("Error: \(error.localizedDescription)")
                throw error
            }
            self.log("Done: \(idx.totalPlays) plays, \(idx.tracks) songs")
            self.enrich.history = idx
            return "Imported \(idx.totalPlays) plays of \(idx.tracks) songs"
        }
    }
    /// Pulls the account's last ~50 plays (Spotify's limit) and merges the ones newer than the export.
    @discardableResult
    func syncRecentPlays() async -> Int {
        guard var h = enrich.history, signedIn else { return 0 }
        guard let j = try? await api.send("GET", "/me/player/recently-played", query: ["limit": "50"]) else { return 0 }
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso2 = ISO8601DateFormatter()
        let cutoff = h.last
        var rows: [(Int, String, String, Int)] = []
        for it in (j["items"] as? [[String: Any]]) ?? [] {
            guard let at = it["played_at"] as? String, let d = iso.date(from: at) ?? iso2.date(from: at),
                  let tr = it["track"] as? [String: Any], let t = parseTrack(tr), !t.isLocal else { continue }
            let e = Int(d.timeIntervalSince1970)
            if e > cutoff { rows.append((e, t.uri, HistoryIndex.nameKey(t.name, t.primaryArtist), t.durationMs)) }
        }
        guard !rows.isEmpty else { return 0 }
        for r in rows.sorted(by: { $0.0 < $1.0 }) { h.add(uri: r.1, key: r.2, epoch: r.0, ms: r.3) }
        enrich.history = h
        let s = h.stored(), target = historyURL
        Task.detached { if let d = try? JSONEncoder().encode(s) { try? d.write(to: target, options: .atomic) } }
        return rows.count
    }
    func removeHistory() {
        enrich.history = nil
        try? FileManager.default.removeItem(at: historyURL)
        say("Listening history removed")
    }

    func bootstrap() async {
        do {
            let me = try await api.send("GET", "/me")
            meId = (me["id"] as? String) ?? ""; meName = (me["display_name"] as? String) ?? meId
            await refreshPlaylists()
        } catch { errorText = error.localizedDescription }
    }

    // MARK: playlists
    func refreshPlaylists() async {
        do {
            let rows = try await api.pageAll("/me/playlists")
            var list: [PlaylistInfo] = rows.compactMap { p in
                guard let id = p["id"] as? String else { return nil }
                let owner = p["owner"] as? [String: Any]
                let cnt = (p["items"] as? [String: Any])?["total"] as? Int ?? (p["tracks"] as? [String: Any])?["total"] as? Int ?? 0
                let imgs = p["images"] as? [[String: Any]]
                let collab = (p["collaborative"] as? Bool) ?? false
                let ownerId = (owner?["id"] as? String) ?? ""
                return PlaylistInfo(id: id, name: (p["name"] as? String) ?? "Playlist", image: (imgs?.last?["url"] as? String) ?? (imgs?.first?["url"] as? String),
                                    total: cnt, ownerId: ownerId, ownerName: (owner?["display_name"] as? String) ?? ownerId,
                                    snapshot: (p["snapshot_id"] as? String) ?? "", isLiked: false, collaborative: collab,
                                    readable: ownerId == meId || collab)
            }
            let liked = try? await api.send("GET", "/me/tracks", query: ["limit": "1"])
            list.insert(PlaylistInfo(id: "liked", name: "Liked Songs", image: nil, total: (liked?["total"] as? Int) ?? 0, ownerId: meId,
                                     ownerName: meName, snapshot: "", isLiked: true), at: 0)
            playlists = list
        } catch { errorText = error.localizedDescription }
    }

    func loadTracks(_ p: PlaylistInfo, report: Bool = false) async throws -> [Track] {
        let rows: [[String: Any]]
        let cb: ((Int, Int) -> Void)? = report ? { [weak self] n, t in Task { @MainActor in self?.setProgress(n, t) } } : nil
        if p.isLiked { rows = try await api.pageAll("/me/tracks", progress: cb) }
        else { rows = try await api.pageAll("/playlists/\(p.id)/items", query: ["additional_types": "track"], progress: cb) }
        var out: [Track] = []
        for r in rows {
            let obj = (r["item"] as? [String: Any]) ?? (r["track"] as? [String: Any])
            if let o = obj, let t = parseTrack(o, addedAt: (r["added_at"] as? String) ?? "") { out.append(t) }
        }
        return out
    }

    /// Fetches audio features, popularity and artist genres for tracks we haven't seen yet.
    func enrichTracks(_ tracks: [Track], features: Bool = true, report: Bool = false) async {
        if features {
            let ids = Array(Set(tracks.filter { !$0.isLocal && enrich.af[$0.tid] == nil }.map { $0.tid }))
            if !ids.isEmpty {
                let all = tracks.count, base = max(0, all - ids.count)
                let r = await Recco.fetch(ids) { [weak self] n, _ in guard report else { return }; Task { @MainActor in self?.setProgress(base + n, all) } }
                for (k, v) in r.af { enrich.af[k] = v }
                for (k, v) in r.pop { enrich.pop[k] = v }
            }
        }
        let ids0 = tracks.allSatisfy { enrich.af[$0.tid] != nil || $0.isLocal }
        let aids = Array(Set(tracks.flatMap { $0.artistIds }.filter { enrich.genres[$0] == nil }))
        var adone = 0
        for chunk in aids.chunks(50) {
            adone += chunk.count; if report, ids0, !aids.isEmpty { setProgress(Int(Double(adone) / Double(aids.count) * Double(tracks.count)), tracks.count) }
            if let j = try? await api.send("GET", "/artists", query: ["ids": chunk.joined(separator: ",")]) {
                for a in (j["artists"] as? [[String: Any]]) ?? [] {
                    if let id = a["id"] as? String { enrich.genres[id] = (a["genres"] as? [String]) ?? [] }
                }
            }
        }
    }

    func duplicate(_ p: PlaylistInfo) {
        run("Duplicating…") {
            let tracks: [Track]
            do { tracks = try await self.loadTracks(p, report: true) }
            catch let e as APIError where e.status == 403 || e.status == 404 {
                throw APIError(status: 0, body: "Spotify doesn't let apps read “\(p.name)” because it isn't yours. Duplicate it inside the Spotify app instead (… menu → Add to other playlist), then it will show up here as your own.")
            }
            guard !tracks.isEmpty else { throw APIError(status: 0, body: "No songs could be read from “\(p.name)”.") }
            self.setProgress(0, tracks.count)
            _ = try await self.createPlaylist(name: p.name + " (copy)", desc: "Copy of \(p.name). Made with Lycro Spotify", tracks: tracks)
            await self.refreshPlaylists()
            return "Created “\(p.name) (copy)” with \(tracks.count) songs"
        }
    }

    // MARK: artists
    func searchArtists(_ q: String) async throws -> [ArtistRef] {
        let j = try await api.send("GET", "/search", query: ["q": q, "type": "artist", "limit": "10"])
        let items = ((j["artists"] as? [String: Any])?["items"] as? [[String: Any]]) ?? []
        return items.compactMap { o in
            guard let id = o["id"] as? String, let n = o["name"] as? String else { return nil }
            let imgs = o["images"] as? [[String: Any]]
            return ArtistRef(id: id, name: n, image: (imgs?.last?["url"] as? String) ?? (imgs?.first?["url"] as? String))
        }
    }
    func artistImage(_ id: String) async -> String? {
        guard let j = try? await api.send("GET", "/artists/\(id)") else { return nil }
        let imgs = j["images"] as? [[String: Any]]
        return (imgs?.last?["url"] as? String) ?? (imgs?.first?["url"] as? String)
    }
    /// Every song by an artist. `everything` also includes features (appears on) and compilations.
    func artistTracks(_ a: ArtistRef, everything: Bool, dedupe: Bool) async throws -> [Track] {
        setProgress(0, 0)
        let groups = everything ? "album,single,appears_on,compilation" : "album,single"
        setNote("Finding releases…")
        let albums = try await api.pageAll("/artists/\(a.id)/albums", query: ["include_groups": groups]) { [weak self] n, t in Task { @MainActor in self?.setProgress(n, t) } }
        let api = self.api
        var out: [Track] = []
        var done = 0
        setProgress(0, albums.count)
        setNote("Collecting songs…")
        func report() { setProgress(done, albums.count); setNote("\(out.count) songs collected from \(done)/\(albums.count) releases") }
        var useBatch = true
        var rest = albums
        // Fast path: 20 releases per request (falls back if Spotify refuses the bulk endpoint).
        if useBatch {
            var processed = 0
            for chunk in albums.chunks(20) {
                let ids = chunk.compactMap { $0["id"] as? String }
                guard let j = try? await api.send("GET", "/albums", query: ["ids": ids.joined(separator: ",")]),
                      let arr = j["albums"] as? [[String: Any]], !arr.isEmpty else { useBatch = false; break }
                for al in arr {
                    guard let aid = al["id"] as? String, let tr = al["tracks"] as? [String: Any] else { continue }
                    var rows = (tr["items"] as? [[String: Any]]) ?? []
                    if let total = tr["total"] as? Int, total > rows.count { rows = (try? await api.pageAll("/albums/\(aid)/tracks")) ?? rows }
                    let m = albumMeta(al)
                    out += rows.compactMap { r in var o = r; o["album"] = m; return parseTrack(o) }
                }
                try Task.checkCancellation()
                processed += chunk.count; done = processed; report()
            }
            if useBatch { rest = [] } else { rest = Array(albums.dropFirst(processed)) }
        }
        // Fallback: one request per release, three at a time.
        for batch in rest.chunks(2) {
            try Task.checkCancellation()
            try await withThrowingTaskGroup(of: [Track].self) { g in
                for al in batch {
                    g.addTask {
                        guard let aid = al["id"] as? String else { return [] }
                        let m = albumMeta(al)
                        let rows = try await api.pageAll("/albums/\(aid)/tracks")
                        return rows.compactMap { r in var o = r; o["album"] = m; return parseTrack(o) }
                    }
                }
                for try await ts in g { out += ts; done += 1; report() }
            }
        }
        setNote("")
        out = out.filter { $0.artistIds.contains(a.id) }.sorted { $0.releaseDate < $1.releaseDate }
        var seen = Set<String>()
        out = out.filter { t in
            if !seen.insert(t.uri).inserted { return false }
            guard dedupe else { return true }
            var n = t.name.lowercased()
            if let r = n.range(of: " - ") { n = String(n[..<r.lowerBound]) }
            while let o = n.firstIndex(of: "("), let c = n[o...].firstIndex(of: ")") { n.removeSubrange(o...c) }
            return seen.insert("n|" + n.trimmingCharacters(in: .whitespaces) + "|" + t.primaryArtist.lowercased()).inserted
        }
        return out
    }

    // MARK: writing
    func createPlaylist(name: String, desc: String = "Made with Lycro Spotify", tracks: [Track]) async throws -> String {
        try await createPlaylist(name: name, desc: desc, uris: tracks.filter { !$0.isLocal }.map { $0.uri })
    }
    func createPlaylist(name: String, desc: String = "Made with Lycro Spotify", uris: [String]) async throws -> String {
        let j = try await api.send("POST", "/me/playlists", body: ["name": name, "public": !privatePlaylists, "description": desc] as [String: Any])
        guard let id = j["id"] as? String else { throw APIError(status: 0, body: "Playlist was not created") }
        try await addUris(id, uris)
        return id
    }
    func addUris(_ id: String, _ uris: [String]) async throws {
        var n = 0
        for c in uris.chunks(100) { try await api.send("POST", "/playlists/\(id)/items", body: ["uris": c]); n += c.count; setProgress(n, uris.count) }
    }
    func rewrite(_ p: PlaylistInfo, with tracks: [Track]) async throws {
        let uris = tracks.filter { !$0.isLocal }.map { $0.uri }
        try await api.send("PUT", "/playlists/\(p.id)/items", body: ["uris": Array(uris.prefix(100))])
        try await addUris(p.id, Array(uris.dropFirst(100)))
    }
    /// Reorders with single-item moves so every track keeps its original "date added".
    func reorderInPlace(_ p: PlaylistInfo, from original: [Track], to target: [Track]) async throws {
        var cur = original.map { $0.uri }
        let want = target.map { $0.uri }
        var moves = 0
        for i in 0..<want.count where cur[i] != want[i] {
            guard let j = cur[(i + 1)...].firstIndex(of: want[i]) else { continue }
            try await api.send("PUT", "/playlists/\(p.id)/items", body: ["range_start": j, "insert_before": i, "range_length": 1])
            let u = cur.remove(at: j); cur.insert(u, at: i)
            moves += 1
            setProgress(i, want.count)
            try Task.checkCancellation()
        }
    }
    /// Saves `working` back to the playlist: moves only if the same tracks, otherwise rewrites.
    func sync(_ p: PlaylistInfo, original: [Track], working: [Track]) async throws {
        if p.isLiked { throw APIError(status: 0, body: "Liked Songs can't be reordered by Spotify. Use Save as new playlist.") }
        if original.map({ $0.uri }).sorted() == working.map({ $0.uri }).sorted() { try await reorderInPlace(p, from: original, to: working) }
        else { try await rewrite(p, with: working) }
    }
    func likeAll(_ tracks: [Track]) async throws {
        let ids = tracks.filter { !$0.isLocal }.map { $0.tid }
        for c in ids.chunks(40) {
            do { try await api.send("PUT", "/me/library", query: ["uris": c.map { "spotify:track:\($0)" }.joined(separator: ",")]) }
            catch { try await api.send("PUT", "/me/tracks", body: ["ids": c]) }
        }
    }
}

func albumMeta(_ al: [String: Any]) -> [String: Any] {
    ["name": al["name"] ?? "", "release_date": al["release_date"] ?? "", "images": al["images"] ?? []]
}

struct Job: Identifiable {
    let id = UUID()
    var title: String
    var done = 0
    var total = 0
    var note = ""
    var minimized = false
    var task: Task<Void, Never>?
    var fraction: Double? { total > 0 ? min(1, Double(done) / Double(total)) : nil }
}
