import SwiftUI

/// A playlist change that is waiting to be pushed to Spotify.
struct QueuedChange: Identifiable {
    let id = UUID()
    let playlist: PlaylistInfo
    let original: [Track]
    var working: [Track]
    var summary: String
}

extension AppModel {
    func queued(_ p: PlaylistInfo) -> QueuedChange? { queue.first { $0.playlist.id == p.id } }

    func enqueue(_ p: PlaylistInfo, original: [Track], working: [Track], summary: String) {
        let c = QueuedChange(playlist: p, original: original, working: working, summary: summary)
        if let i = queue.firstIndex(where: { $0.playlist.id == p.id }) { queue[i] = c } else { queue.append(c) }
        toast = "Added to queue (\(queue.count))"
    }

    /// Pushes every queued change, one playlist after another. Failed ones stay in the queue.
    func pushQueue() {
        let items = queue
        guard !items.isEmpty else { return }
        run("Pushing \(items.count) change\(items.count == 1 ? "" : "s")…") { [self] in
            var failed: [String] = []
            for (i, c) in items.enumerated() {
                try Task.checkCancellation()
                setNote("\(i + 1)/\(items.count) · \(c.playlist.name)")
                do {
                    try await sync(c.playlist, original: c.original, working: c.working)
                    queue.removeAll { $0.id == c.id }
                } catch is CancellationError { throw CancellationError() }
                catch { failed.append("\(c.playlist.name): \(error.localizedDescription)") }
            }
            await refreshPlaylists()
            if failed.isEmpty { return "All changes pushed" }
            errorText = "Some changes failed and stay in the queue:\n" + failed.joined(separator: "\n")
            return nil
        }
    }
}

struct QueueView: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if m.queue.isEmpty {
                        Text("Nothing queued.\nOpen a playlist, make your changes, then tap “Add to queue”. Queue as many as you like and push them all here.")
                            .multilineTextAlignment(.center).foregroundStyle(m.theme.sub).padding(.top, 60).padding(.horizontal, 24)
                    } else {
                        ForEach(m.queue) { c in
                            HStack(spacing: 12) {
                                Cover(url: c.playlist.image, size: 52)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.playlist.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Text("\(c.summary) · \(c.working.count) songs").font(.caption).foregroundStyle(m.theme.sub)
                                }
                                Spacer()
                                Button { m.queue.removeAll { $0.id == c.id } } label: { Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(m.theme.sub) }
                            }.padding(12).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                        }
                        Button { m.pushQueue() } label: { GlassLabel(title: "Confirm and push \(m.queue.count) change\(m.queue.count == 1 ? "" : "s")", icon: "arrow.up.circle.fill") }
                        Button(role: .destructive) { m.queue.removeAll() } label: { GlassLabel(title: "Clear queue", icon: "trash") }
                    }
                }.padding(16)
            }
            .navigationTitle("Queue")
        }
    }
}

// MARK: saved to disk so the queue survives closing the app
private struct TrackDTO: Codable {
    var tid, uri, name: String; var artists, artistIds: [String]; var album, releaseDate: String
    var durationMs: Int; var explicit: Bool; var addedAt: String; var image: String?; var isLocal: Bool
    init(_ t: Track) { tid = t.tid; uri = t.uri; name = t.name; artists = t.artists; artistIds = t.artistIds; album = t.album; releaseDate = t.releaseDate; durationMs = t.durationMs; explicit = t.explicit; addedAt = t.addedAt; image = t.image; isLocal = t.isLocal }
    var track: Track { Track(tid: tid, uri: uri, name: name, artists: artists, artistIds: artistIds, album: album, releaseDate: releaseDate, durationMs: durationMs, explicit: explicit, addedAt: addedAt, image: image, isLocal: isLocal) }
}
private struct QueueItemDTO: Codable { var playlist: PlaylistInfo; var original: [TrackDTO]; var working: [Int]; var summary: String }

extension AppModel {
    private var queueURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("queue.json")
    }
    func saveQueue() {
        let items: [QueueItemDTO] = queue.map { c in
            var index: [UUID: Int] = [:]
            for (i, t) in c.original.enumerated() { index[t.id] = i }
            return QueueItemDTO(playlist: c.playlist, original: c.original.map(TrackDTO.init), working: c.working.compactMap { index[$0.id] }, summary: c.summary)
        }
        if items.isEmpty { try? FileManager.default.removeItem(at: queueURL); return }
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: queueURL, options: .atomic) }
    }
    func loadQueue() -> [QueuedChange] {
        guard let data = try? Data(contentsOf: queueURL), let items = try? JSONDecoder().decode([QueueItemDTO].self, from: data) else { return [] }
        return items.map { i in
            let orig = i.original.map { $0.track }
            return QueuedChange(playlist: i.playlist, original: orig, working: i.working.compactMap { $0 < orig.count ? orig[$0] : nil }, summary: i.summary)
        }
    }
}
