import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var m: AppModel
    @State private var tab = 0
    var body: some View {
        let t = m.theme
        ZStack {
            Backdrop()
            if !m.signedIn {
                SetupView()
            } else {
                TabView(selection: $tab) {
                    LibraryView().tabItem { Label("Library", systemImage: "music.note.list") }.tag(0)
                    DiscoverView().tabItem { Label("Discover", systemImage: "sparkles") }.tag(1)
                    ArtistsView().tabItem { Label("Artists", systemImage: "music.mic") }.tag(2)
                    StatsView().tabItem { Label("Stats", systemImage: "chart.bar.fill") }.tag(3)
                    QueueView().tabItem { Label("Queue", systemImage: "tray.full.fill") }.badge(m.queue.count).tag(5)
                    SettingsView().tabItem { Label("Settings", systemImage: "gearshape.fill") }.tag(4)
                }
            }
            BusyOverlay()
            VStack {
                Spacer()
                if let s = m.toast {
                    Text(s).font(.subheadline.weight(.semibold)).padding(.horizontal, 16).padding(.vertical, 10).glass(16)
                        .padding(.bottom, 90).transition(.opacity)
                }
            }
        }
        .foregroundStyle(t.text)
        .tint(t.accent)
        .sheet(item: $m.artistTarget) { a in
            ArtistSheet(artist: a).environmentObject(m).presentationDetents([.medium, .large])
        }
        .animation(.easeInOut(duration: 0.2), value: m.busy)
        .animation(.easeInOut(duration: 0.2), value: m.toast)
        .onChange(of: tab) { _ in for i in m.jobs.indices { m.jobs[i].minimized = true } }
        .alert("Something went wrong", isPresented: Binding(get: { m.errorText != nil }, set: { if !$0 { m.errorText = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(m.errorText ?? "") }
    }
}

struct SetupView: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Lycro Spotify").font(.system(size: 34, weight: .bold, design: .rounded)).padding(.top, 40)
                Text("Sort, clean, filter, merge and analyse your playlists. Free and open source.").foregroundStyle(m.theme.sub)
                Card {
                    Text("One-time setup").font(.headline)
                    Text("Spotify only lets each person use their own app key, so this takes a minute:").font(.subheadline)
                    Text("1. Open developer.spotify.com/dashboard and create an app.\n2. Add this Redirect URI:\n3. Tick “Web API”, save, copy the Client ID.\n4. Paste it below. If you're not the app owner, ask the owner to add your Spotify email under User Management.")
                        .font(.footnote).foregroundStyle(m.theme.sub)
                    Text(SpotifyAPI.redirect).font(.footnote.monospaced()).textSelection(.enabled)
                    Button { UIPasteboard.general.string = SpotifyAPI.redirect } label: { GlassLabel(title: "Copy redirect URI", icon: "doc.on.doc") }
                    Link("Open Spotify dashboard", destination: URL(string: "https://developer.spotify.com/dashboard")!).font(.subheadline.weight(.semibold))
                }
                Card {
                    TextField("Spotify Client ID", text: $m.clientId).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(12).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    Button { m.signIn() } label: {
                        Text("Sign in with Spotify").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(m.theme.accent, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.black.opacity(0.85))
                    }
                }
            }.padding(20)
        }
    }
}

struct LibraryView: View {
    @EnvironmentObject var m: AppModel
    @State private var combine = false
    @State private var query = ""
    @State private var dupAsk: PlaylistInfo?
    var shown: [PlaylistInfo] { query.isEmpty ? m.playlists : m.playlists.filter { $0.name.localizedCaseInsensitiveContains(query) } }
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(shown) { p in
                        if p.readable || p.isLiked {
                            NavigationLink(value: p) { row(p).contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous)) }.buttonStyle(.plain)
                        } else {
                            Button { dupAsk = p } label: { row(p).opacity(0.45).contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous)) }.buttonStyle(.plain)
                        }
                    }
                    if m.playlists.contains(where: { !$0.readable }) {
                        Text("Greyed-out playlists belong to other people. Spotify only lets apps read playlists you own or collaborate on.")
                            .font(.caption).foregroundStyle(m.theme.sub).padding(.top, 8)
                    }
                }.padding(16)
            }
            .refreshable { await m.refreshPlaylists() }
            .navigationTitle("Library")
            .searchable(text: $query)
            .navigationDestination(for: PlaylistInfo.self) { PlaylistView(playlist: $0) }
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button { combine = true } label: { Image(systemName: "rectangle.stack.badge.plus") } } }
            .sheet(isPresented: $combine) { CombineSheet() }
            .confirmationDialog(dupAsk?.name ?? "", isPresented: Binding(get: { dupAsk != nil }, set: { if !$0 { dupAsk = nil } }), titleVisibility: .visible) {
                if let p = dupAsk {
                    Button("Create a duplicate of this playlist") { m.duplicate(p) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("This playlist belongs to someone else. Spotify may refuse to let apps read it; if so you'll see a message.") }
            .scrollContentBackground(.hidden)
        }
    }
    func row(_ p: PlaylistInfo) -> some View {
        HStack(spacing: 12) {
            if p.isLiked { Image(systemName: "heart.fill").frame(width: 52, height: 52).background(m.theme.accent.opacity(0.35), in: RoundedRectangle(cornerRadius: 10)) }
            else { Cover(url: p.image, size: 52) }
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.headline).lineLimit(1)
                Text("\(p.total) songs" + (p.isLiked ? "" : " · \(p.ownerName)")).font(.caption).foregroundStyle(m.theme.sub).lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(m.theme.sub)
        }.padding(10).glass(18).contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct CombineSheet: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) var dismiss
    enum Op: String, CaseIterable, Identifiable { case merge = "Merge", common = "Common songs", only = "Only in first", copy = "Copy"; var id: String { rawValue } }
    @State private var picked: [String] = []
    @State private var op: Op = .merge
    @State private var dedupe = true
    @State private var name = "Combined playlist"
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("Operation", selection: $op) { ForEach(Op.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                    Text(hint).font(.footnote).foregroundStyle(m.theme.sub)
                    if op == .merge { Toggle("Remove duplicates", isOn: $dedupe) }
                    TextField("New playlist name", text: $name).padding(12).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    ForEach(m.playlists.filter { $0.readable || $0.isLiked }) { p in
                        let idx = picked.firstIndex(of: p.id)
                        HStack {
                            Text(idx.map { "\($0 + 1)" } ?? "").font(.caption.bold()).frame(width: 22)
                            Text(p.name).lineLimit(1)
                            Spacer(); Text("\(p.total)").foregroundStyle(m.theme.sub)
                        }
                        .padding(10).glass(12).contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .onTapGesture { if let i = idx { picked.remove(at: i) } else { picked.append(p.id) } }
                    }
                }.padding(16)
            }
            .navigationTitle("Combine playlists").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) { Button("Create") { create() }.disabled(picked.count < (op == .copy ? 1 : 2)) }
            }
        }
    }
    var hint: String {
        switch op {
        case .merge: return "Tap playlists in order. All songs go into one new playlist."
        case .common: return "Songs that appear in every selected playlist."
        case .only: return "Songs in the first selected playlist that are in none of the others."
        case .copy: return "Duplicates the first selected playlist."
        }
    }
    func create() {
        let ids = picked, op = op, dedupe = dedupe, name = name
        dismiss()
        m.run("Building playlist…") {
            var lists: [[Track]] = []
            for id in ids { if let p = m.playlists.first(where: { $0.id == id }) { lists.append(try await m.loadTracks(p, report: true)) } }
            var out: [Track]
            switch op {
            case .merge: out = Tools.union(lists, dedupe: dedupe)
            case .common: out = lists.dropFirst().reduce(lists[0]) { Tools.intersection($0, $1) }
            case .only: out = lists.dropFirst().reduce(lists[0]) { Tools.difference($0, $1) }
            case .copy: out = lists[0]
            }
            _ = try await m.createPlaylist(name: name, tracks: out)
            await m.refreshPlaylists()
            return "Created “\(name)” with \(out.count) songs"
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var m: AppModel
    @State private var histPlaylist = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Card {
                        Text("Signed in as \(m.meName)").font(.headline)
                        Button(role: .destructive) { m.signOut() } label: { GlassLabel(title: "Sign out", icon: "rectangle.portrait.and.arrow.right") }
                    }
                    Card {
                        Text("Spotify app").font(.headline)
                        TextField("Client ID", text: $m.clientId).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding(10).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                        Text("Redirect URI: \(SpotifyAPI.redirect)").font(.caption).foregroundStyle(m.theme.sub).textSelection(.enabled)
                    }
                    Card {
                        Text("Listening history").font(.headline)
                        if let h = m.enrich.history {
                            Text("\(h.totalPlays) plays of \(h.tracks) songs, \(HistoryIndex.day(h.first)) → \(HistoryIndex.day(h.last)). Imported \(HistoryIndex.day(Int(h.importedAt.timeIntervalSince1970)))")
                                .font(.footnote).foregroundStyle(m.theme.sub)
                            HStack {
                                Button { DocPicker.shared.present { urls in m.importHistory(urls) } } label: { GlassLabel(title: "Replace", icon: "square.and.arrow.down") }
                                Button { histPlaylist = true } label: { GlassLabel(title: "Playlist", icon: "clock.arrow.circlepath") }
                                Button(role: .destructive) { m.removeHistory() } label: { GlassLabel(title: "Remove", icon: "trash") }
                            }
                        } else {
                            Text("Import your Spotify data export (.zip) to sort playlists by what you listened to first, last or most.")
                                .font(.footnote).foregroundStyle(m.theme.sub)
                            HStack {
                                Button { DocPicker.shared.present { urls in m.importHistory(urls) } } label: { GlassLabel(title: "Import .zip", icon: "square.and.arrow.down") }
                                Button { m.importHistoryFromClipboard() } label: { GlassLabel(title: "Paste from clipboard", icon: "doc.on.clipboard") }
                            }
                            Text("Easiest: import the zip on lycro.net/spotify, tap “Copy for iPhone app” in its Settings, then tap Paste here.").font(.caption).foregroundStyle(m.theme.sub)
                        }
                        if !m.importLog.isEmpty {
                            Text(m.importLog).font(.caption2.monospaced()).foregroundStyle(m.theme.sub).textSelection(.enabled)
                            Button { m.importLog = "" } label: { Text("Clear log").font(.caption.weight(.semibold)) }
                        }
                        Text("Request it at spotify.com/account/privacy → “Extended streaming history”. It's processed on this device: only the first/last play, play count and time per song are kept (plays under 30 s are ignored). IP addresses and device info are discarded.")
                            .font(.caption).foregroundStyle(m.theme.sub)
                    }
                    Card {
                        Toggle("Haptics", isOn: $m.haptics)
                        Toggle("Reduce effects", isOn: $m.reduceEffects)
                        Toggle("Create new playlists as private", isOn: $m.privatePlaylists)
                    }
                    Card {
                        Text("About").font(.headline)
                        Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") (build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))").font(.caption).foregroundStyle(m.theme.sub)
                        Text("Audio features (BPM, energy, key…) and popularity come from the free ReccoBeats API because Spotify closed those endpoints to new apps. A few tracks may have no data and sort last.")
                            .font(.footnote).foregroundStyle(m.theme.sub)
                        Link("Web version: lycro.net/spotify", destination: URL(string: "https://lycro.net/spotify")!)
                        Link("Source code", destination: URL(string: "https://github.com/Lycro0/lycro-spotify")!)
                    }
                }.padding(16)
            }
            .navigationTitle("Settings")
            .sheet(isPresented: $histPlaylist) { HistoryPlaylistSheet().environmentObject(m).presentationDetents([.large]) }
        }
    }
}
