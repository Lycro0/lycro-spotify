import SwiftUI

struct ArtistsView: View {
    @EnvironmentObject var m: AppModel
    @State private var query = ""
    @State private var results: [ArtistRef] = []
    @State private var searching = false
    var body: some View {
        NavigationStack {
            ZStack {
                Backdrop()
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if results.isEmpty {
                            Card {
                                Text("Artist playlists").font(.headline)
                                Text("Search for any artist, then build a playlist of all their releases, or everything they appear on including features and compilations. You can also tap any song in a playlist and pick its artist.")
                                    .font(.footnote).foregroundStyle(m.theme.sub)
                            }
                        }
                        ForEach(results) { a in
                            Button { m.artistTarget = a } label: {
                                HStack(spacing: 12) {
                                    Cover(url: a.image, size: 52)
                                    Text(a.name).font(.headline).lineLimit(1)
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(m.theme.sub)
                                }.padding(10).glass(18).contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            }.buttonStyle(.plain)
                        }
                        if searching { ProgressView().padding() }
                    }.padding(16)
                }
            }
            .foregroundStyle(m.theme.text)
            .navigationTitle("Artists")
            .searchable(text: $query, prompt: "Search artists")
            .onSubmit(of: .search) { Task { await run() } }
            .onChange(of: query) { q in if q.trimmingCharacters(in: .whitespaces).isEmpty { results = [] } }
        }
    }
    func run() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true; defer { searching = false }
        do { results = try await m.searchArtists(q) } catch { m.errorText = error.localizedDescription }
    }
}

struct ArtistSheet: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) var dismiss
    @State var artist: ArtistRef
    @State private var everything = false
    @State private var dedupe = true
    init(artist: ArtistRef) { _artist = State(initialValue: artist) }
    var body: some View {
        SheetFrame(title: "Artist playlist") {
            HStack(spacing: 14) {
                Cover(url: artist.image, size: 72)
                Text(artist.name).font(.title2.bold()).lineLimit(2)
                Spacer()
            }
            Picker("Songs", selection: $everything) {
                Text("Their releases").tag(false)
                Text("Everything").tag(true)
            }.pickerStyle(.segmented)
            Text(everything
                 ? "Every song they are on: albums, singles, compilations, and tracks they are featured on."
                 : "Only songs from their own albums and singles.")
                .font(.footnote).foregroundStyle(m.theme.sub)
            Toggle("Skip duplicate versions (remasters, re-releases)", isOn: $dedupe)
            Button { create() } label: { GlassLabel(title: "Create playlist", icon: "plus.circle.fill") }
            Text("Songs are ordered by release date. Large catalogues can take a minute.").font(.caption).foregroundStyle(m.theme.sub)
        }
        .task { if artist.image == nil, let u = await m.artistImage(artist.id) { artist.image = u } }
    }
    func create() {
        let a = artist, ev = everything, dd = dedupe
        dismiss()
        m.run("Collecting songs…") {
            let tracks = try await m.artistTracks(a, everything: ev, dedupe: dd)
            guard !tracks.isEmpty else { throw APIError(status: 0, body: "No songs found for \(a.name).") }
            m.setProgress(0, tracks.count)
            let name = ev ? "\(a.name) – everything" : "\(a.name) – all songs"
            _ = try await m.createPlaylist(name: name, desc: "All songs by \(a.name). Made with Lycro Spotify", tracks: tracks)
            await m.refreshPlaylists()
            return "Created “\(name)” with \(tracks.count) songs"
        }
    }
}
