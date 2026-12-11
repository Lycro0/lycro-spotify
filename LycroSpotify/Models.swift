import Foundation

struct Track: Identifiable, Hashable {
    let id = UUID()
    var tid: String
    var uri: String
    var name: String
    var artists: [String]
    var artistIds: [String]
    var album: String
    var releaseDate: String
    var durationMs: Int
    var explicit: Bool
    var addedAt: String
    var image: String?
    var isLocal: Bool

    var primaryArtist: String { artists.first ?? "" }
    var artistLine: String { artists.joined(separator: ", ") }
    var year: Int? { Int(releaseDate.prefix(4)) }
    var decade: String { if let y = year { return "\(y / 10 * 10)s" } else { return "Unknown" } }
    var durationText: String { let s = durationMs / 1000; return String(format: "%d:%02d", s / 60, s % 60) }
    var spotifyURL: URL? { isLocal ? nil : URL(string: "https://open.spotify.com/track/\(tid)") }
    var youtubeURL: URL? {
        let q = "\(name) \(primaryArtist)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return URL(string: "https://music.youtube.com/search?q=\(q)")
    }
}

struct AF: Hashable {
    var acousticness = 0.0, danceability = 0.0, energy = 0.0, instrumentalness = 0.0
    var liveness = 0.0, loudness = 0.0, speechiness = 0.0, tempo = 0.0, valence = 0.0
    var key = -1, mode = 1
}

struct Enrichment {
    var af: [String: AF] = [:]          // by track id
    var pop: [String: Int] = [:]        // by track id
    var genres: [String: [String]] = [:] // by artist id
    var history: HistoryIndex? = nil     // from the user's Spotify data export
}

struct PlaylistInfo: Identifiable, Hashable, Codable {
    let id: String
    var name: String
    var image: String?
    var total: Int
    var ownerId: String
    var ownerName: String
    var snapshot: String
    var isLiked = false
    var collaborative = false
    var readable = true
}

enum SortKey: String, CaseIterable, Identifiable {
    case dateAdded, firstListened, lastListened, playCount, timeListened, releaseDate, title, artist, album, duration, popularity, tempo, energy, danceability
    case valence, acousticness, instrumentalness, speechiness, liveness, loudness, key, genre, explicit
    var id: String { rawValue }
    var title: String {
        switch self {
        case .dateAdded: return "Date added"
        case .firstListened: return "First listened (my history)"
        case .lastListened: return "Last listened (my history)"
        case .playCount: return "Play count (my history)"
        case .timeListened: return "Time listened (my history)"
        case .releaseDate: return "Release date"
        case .title: return "Track name"
        case .artist: return "Artist"
        case .album: return "Album"
        case .duration: return "Length"
        case .popularity: return "Popularity"
        case .tempo: return "Tempo (BPM)"
        case .energy: return "Energy"
        case .danceability: return "Danceability"
        case .valence: return "Mood (valence)"
        case .acousticness: return "Acousticness"
        case .instrumentalness: return "Instrumentalness"
        case .speechiness: return "Speechiness"
        case .liveness: return "Liveness"
        case .loudness: return "Loudness"
        case .key: return "Key"
        case .genre: return "Genre"
        case .explicit: return "Explicit"
        }
    }
    var isText: Bool { [.dateAdded, .releaseDate, .title, .artist, .album, .genre].contains(self) }
    var needsHistory: Bool { [.firstListened, .lastListened, .playCount, .timeListened].contains(self) }
    var needsFeatures: Bool { [.tempo, .energy, .danceability, .valence, .acousticness, .instrumentalness, .speechiness, .liveness, .loudness, .key].contains(self) }
}

struct SortLevel: Identifiable, Hashable {
    let id = UUID()
    var key: SortKey
    var ascending: Bool
}

enum Mood: String, CaseIterable, Identifiable, Hashable {
    case happy = "😊 Happy", energetic = "⚡️ Energetic", party = "🎉 Party", chill = "😌 Chill"
    case romantic = "💕 Romantic", sad = "😢 Sad", angry = "😠 Angry", focus = "🎧 Focus"
    var id: String { rawValue }
    static func of(_ f: AF) -> Mood {
        if f.valence < 0.35 && f.energy >= 0.7 { return .angry }
        if f.valence < 0.35 { return .sad }
        if f.danceability >= 0.7 && f.energy >= 0.6 { return .party }
        if f.energy >= 0.75 { return .energetic }
        if f.valence >= 0.6 && f.energy >= 0.45 { return .happy }
        if f.instrumentalness >= 0.5 { return .focus }
        if f.acousticness >= 0.5 && f.valence >= 0.4 { return .romantic }
        return .chill
    }
}

struct Criteria {
    var bpmLo = 0.0, bpmHi = 250.0
    var energyLo = 0.0, energyHi = 1.0
    var danceLo = 0.0, danceHi = 1.0
    var valenceLo = 0.0, valenceHi = 1.0
    var genres: Set<String> = []
    var decades: Set<String> = []
    var keys: Set<Int> = []
    var moods: Set<Mood> = []
    var explicitMode = 0 // 0 any, 1 only explicit, 2 clean only
    var text = ""
    var usesFeatures: Bool {
        bpmLo > 0 || bpmHi < 250 || energyLo > 0 || energyHi < 1 || danceLo > 0 || danceHi < 1
            || valenceLo > 0 || valenceHi < 1 || !keys.isEmpty || !moods.isEmpty
    }
}

struct Rec: Identifiable, Hashable {
    let id: String   // spotify track id
    var title: String
    var artist: String
}

struct ArtistRef: Identifiable, Hashable {
    var id: String
    var name: String
    var image: String?
}
