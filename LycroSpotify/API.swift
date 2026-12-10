import Foundation
import AuthenticationServices
import CryptoKit
import UIKit

struct Tokens: Codable { var access: String; var refresh: String; var expires: Date }

struct APIError: LocalizedError {
    let status: Int
    let body: String
    var errorDescription: String? {
        if status == 0 { return body }
        if status == 403 { return "Spotify said 403 (forbidden). Your account may not be added to the app's user list, or the app owner needs Premium. \(body.prefix(120))" }
        return "Spotify error \(status): \(body.prefix(160))"
    }
}

final class WebAuthPresenter: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return scene?.windows.first(where: { $0.isKeyWindow }) ?? ASPresentationAnchor()
    }
}

/// Paces every Spotify request: at most `perMinute` in any rolling 60 s window, and never faster than `spacing`.
actor RateGate {
    static let shared = RateGate()
    private let perMinute = 90
    private let spacing: TimeInterval = 0.3
    private var stamps: [Date] = []
    private var last = Date.distantPast
    func wait(onWait: (@Sendable (Int) -> Void)? = nil) async throws {
        while true {
            let now = Date()
            stamps.removeAll { now.timeIntervalSince($0) >= 60 }
            var delay = max(0, spacing - now.timeIntervalSince(last))
            if stamps.count >= perMinute, let oldest = stamps.first { delay = max(delay, 60 - now.timeIntervalSince(oldest) + 0.05) }
            if delay <= 0 { break }
            if delay > 1.5 { onWait?(Int(delay.rounded(.up))) }
            try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        }
        let t = Date(); stamps.append(t); last = t
    }
}

final class SpotifyAPI {
    /// Called when Spotify asks us to wait (HTTP 429), with the seconds to wait.
    static var onRateLimit: ((Int) -> Void)?
    static var onPacing: (@Sendable (Int) -> Void)?
    /// While set in the future, Spotify has locked this app out (HTTP 429 with a long Retry-After).
    static var blockedUntil: Date?
    static var blockedClient = ""
    static func lockoutText(_ until: Date) -> String {
        let s = max(0, Int(until.timeIntervalSinceNow)), h = s / 3600, m = (s % 3600) / 60
        return "Spotify has temporarily blocked this app for making too many requests. It will work again in about \(h > 0 ? "\(h)h " : "")\(m)m. Nothing is broken; just wait it out (the website and other apps on the same Client ID share this limit)."
    }
    static let redirect = "https://www.lycro.net/spotify/callback/"
    static let scopes = "playlist-read-private playlist-read-collaborative playlist-modify-public playlist-modify-private user-library-read user-library-modify user-top-read user-read-recently-played"

    var clientId = "" { didSet { if clientId != oldValue { Self.blockedUntil = nil; Self.blockedClient = "" } } }
    var tokens: Tokens? {
        didSet {
            if let t = tokens, let d = try? JSONEncoder().encode(t) { UserDefaults.standard.set(d, forKey: "tokens") }
            else if tokens == nil { UserDefaults.standard.removeObject(forKey: "tokens") }
        }
    }
    private var session: ASWebAuthenticationSession?
    private let presenter = WebAuthPresenter()

    init() {
        if let d = UserDefaults.standard.data(forKey: "tokens") { tokens = try? JSONDecoder().decode(Tokens.self, from: d) }
    }

    // MARK: auth (PKCE)
    private func randomString(_ n: Int) -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return String((0..<n).map { _ in chars.randomElement()! })
    }
    private func b64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    @MainActor func signIn() async throws {
        let verifier = randomString(96)
        let challenge = b64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        var c = URLComponents(string: "https://accounts.spotify.com/authorize")!
        c.queryItems = [
            .init(name: "client_id", value: clientId), .init(name: "response_type", value: "code"),
            .init(name: "redirect_uri", value: Self.redirect), .init(name: "scope", value: Self.scopes),
            .init(name: "code_challenge_method", value: "S256"), .init(name: "code_challenge", value: challenge),
            .init(name: "show_dialog", value: "false")
        ]
        let url: URL = try await withCheckedThrowingContinuation { cont in
            let s = ASWebAuthenticationSession(url: c.url!, callbackURLScheme: "lycrospotify") { u, err in
                if let u { cont.resume(returning: u) } else { cont.resume(throwing: err ?? URLError(.cancelled)) }
            }
            s.presentationContextProvider = presenter
            s.prefersEphemeralWebBrowserSession = false
            session = s
            s.start()
        }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let e = items.first(where: { $0.name == "error" })?.value { throw APIError(status: 400, body: e) }
        guard let code = items.first(where: { $0.name == "code" })?.value else { throw URLError(.badServerResponse) }
        try await token(["grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirect, "client_id": clientId, "code_verifier": verifier])
    }

    private func token(_ form: [String: String]) async throws {
        var req = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = form.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")" }.joined(separator: "&").data(using: .utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let a = j["access_token"] as? String else {
            throw APIError(status: status, body: String(data: data, encoding: .utf8) ?? "")
        }
        tokens = Tokens(access: a, refresh: (j["refresh_token"] as? String) ?? tokens?.refresh ?? "", expires: Date().addingTimeInterval((j["expires_in"] as? Double) ?? 3600))
    }

    func refresh() async throws {
        guard let r = tokens?.refresh, !r.isEmpty else { throw APIError(status: 401, body: "Signed out") }
        try await token(["grant_type": "refresh_token", "refresh_token": r, "client_id": clientId])
    }

    // MARK: requests
    @discardableResult
    func send(_ method: String, _ path: String, query: [String: String] = [:], body: Any? = nil, retry: Bool = true, attempt: Int = 0) async throws -> [String: Any] {
        if let u = Self.blockedUntil, Self.blockedClient == clientId { if u > Date() { throw APIError(status: 0, body: Self.lockoutText(u)) } else { Self.blockedUntil = nil } }
        try await RateGate.shared.wait { s in Self.onPacing?(s) }
        if let t = tokens, t.expires < Date().addingTimeInterval(60) { try await refresh() }
        guard let tok = tokens?.access else { throw APIError(status: 401, body: "Not signed in") }
        var c = URLComponents(string: path.hasPrefix("http") ? path : "https://api.spotify.com/v1" + path)!
        if !query.isEmpty { c.queryItems = (c.queryItems ?? []) + query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var req = URLRequest(url: c.url!)
        req.httpMethod = method
        req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        if let body { req.httpBody = try JSONSerialization.data(withJSONObject: body); req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let http = resp as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        if status == 429 && attempt < 5 {
            let wait = Double(http?.value(forHTTPHeaderField: "Retry-After") ?? "2") ?? 2
            if wait > 60 { let u = Date().addingTimeInterval(wait); Self.blockedUntil = u; Self.blockedClient = clientId; throw APIError(status: 0, body: Self.lockoutText(u)) }
            Self.onRateLimit?(Int(wait))
            try await Task.sleep(nanoseconds: UInt64((wait + 0.5) * 1_000_000_000))
            return try await send(method, path, query: query, body: body, retry: retry, attempt: attempt + 1)
        }
        if status == 401 && retry {
            try await refresh()
            return try await send(method, path, query: query, body: body, retry: false, attempt: attempt)
        }
        guard (200..<300).contains(status) else { throw APIError(status: status, body: String(data: data, encoding: .utf8) ?? "") }
        if data.isEmpty { return [:] }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    /// Pages through a list endpoint, calling `progress` with the running count.
    private var limitFor: [String: Int] = [:]
    /// Pages through a list endpoint, calling `progress` with the running count.
    /// Falls back to smaller page sizes when Spotify answers "Invalid limit" for an endpoint.
    func pageAll(_ path: String, query: [String: String] = [:], progress: ((Int, Int) -> Void)? = nil) async throws -> [[String: Any]] {
        let kind: String = path.split(separator: "/").filter { !$0.contains(where: { $0.isNumber }) || $0.count < 8 }.map { String($0) }.joined(separator: "/")
        let sizes = [50, 20, 10, 5]
        var out: [[String: Any]] = []
        var offset = 0
        while true {
            try Task.checkCancellation()
            var j: [String: Any]? = nil
            var lastErr: Error?
            for size in sizes where size <= (limitFor[kind] ?? 50) {
                var q = query; q["limit"] = String(size); q["offset"] = String(offset)
                do { j = try await send("GET", path, query: q); limitFor[kind] = size; break }
                catch let e as APIError where e.status == 400 && e.body.contains("limit") { lastErr = e; continue }
            }
            guard let page = j else { throw lastErr ?? APIError(status: 400, body: "Invalid limit") }
            let items = (page["items"] as? [[String: Any]]) ?? []
            out += items
            let total = (page["total"] as? Int) ?? out.count
            progress?(out.count, total)
            if items.isEmpty || out.count >= total || (page["next"] as? String) == nil { break }
            offset += items.count
        }
        return out
    }
}

// MARK: parsing
func parseTrack(_ o: [String: Any], addedAt: String = "") -> Track? {
    guard let uri = o["uri"] as? String else { return nil }
    if let type = o["type"] as? String, type != "track" { return nil }
    let artists = (o["artists"] as? [[String: Any]]) ?? []
    let album = o["album"] as? [String: Any]
    let imgs = album?["images"] as? [[String: Any]]
    return Track(
        tid: (o["id"] as? String) ?? uri, uri: uri, name: (o["name"] as? String) ?? "Unknown",
        artists: artists.compactMap { $0["name"] as? String }, artistIds: artists.compactMap { $0["id"] as? String },
        album: (album?["name"] as? String) ?? "", releaseDate: (album?["release_date"] as? String) ?? "",
        durationMs: (o["duration_ms"] as? Int) ?? 0, explicit: (o["explicit"] as? Bool) ?? false,
        addedAt: addedAt, image: (imgs?.last?["url"] as? String) ?? (imgs?.first?["url"] as? String),
        isLocal: (o["is_local"] as? Bool) ?? false)
}

// MARK: ReccoBeats (keyless: audio features, popularity, recommendations)
enum Recco {
    static let base = "https://api.reccobeats.com/v1"

    static func get(_ path: String, _ q: [String: String], attempt: Int = 0) async throws -> [String: Any] {
        var c = URLComponents(string: base + path)!
        c.queryItems = q.map { URLQueryItem(name: $0.key, value: $0.value) }
        let (data, resp) = try await URLSession.shared.data(from: c.url!)
        let http = resp as? HTTPURLResponse
        if http?.statusCode == 429 && attempt < 4 {
            let wait = Double(http?.value(forHTTPHeaderField: "Retry-After") ?? "2") ?? 2
            try await Task.sleep(nanoseconds: UInt64((wait + 0.3) * 1_000_000_000))
            return try await get(path, q, attempt: attempt + 1)
        }
        guard http?.statusCode == 200 else { throw APIError(status: http?.statusCode ?? 0, body: "ReccoBeats") }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    static func spotifyId(_ href: String?) -> String? {
        guard let h = href else { return nil }
        return h.split(separator: "/").last.map { String($0.split(separator: "?").first ?? "") }
    }

    static func fetch(_ ids: [String], progress: ((Int, Int) -> Void)? = nil) async -> (af: [String: AF], pop: [String: Int]) {
        var af: [String: AF] = [:], pop: [String: Int] = [:]
        for chunk in stride(from: 0, to: ids.count, by: 40).map({ Array(ids[$0..<min($0 + 40, ids.count)]) }) {
            let joined = chunk.joined(separator: ",")
            defer { progress?(min(ids.count, (ids.firstIndex(of: chunk[0]) ?? 0) + chunk.count), ids.count) }
            if let j = try? await get("/audio-features", ["ids": joined]), let arr = j["content"] as? [[String: Any]] {
                for o in arr {
                    guard let id = spotifyId(o["href"] as? String) else { continue }
                    func d(_ k: String) -> Double { (o[k] as? Double) ?? Double((o[k] as? Int) ?? 0) }
                    af[id] = AF(acousticness: d("acousticness"), danceability: d("danceability"), energy: d("energy"),
                                instrumentalness: d("instrumentalness"), liveness: d("liveness"), loudness: d("loudness"),
                                speechiness: d("speechiness"), tempo: d("tempo"), valence: d("valence"),
                                key: (o["key"] as? Int) ?? -1, mode: (o["mode"] as? Int) ?? 1)
                }
            }
            if let j = try? await get("/track", ["ids": joined]), let arr = j["content"] as? [[String: Any]] {
                for o in arr { if let id = spotifyId(o["href"] as? String), let p = o["popularity"] as? Int { pop[id] = p } }
            }
        }
        return (af, pop)
    }

    static func recommend(seeds: [String], size: Int, targets: [String: Double]) async throws -> [Rec] {
        var q: [String: String] = ["size": String(min(size, 100)), "seeds": seeds.prefix(5).joined(separator: ",")]
        for (k, v) in targets { q[k] = String(v) }
        let j = try await get("/track/recommendation", q)
        return ((j["content"] as? [[String: Any]]) ?? []).compactMap { o in
            guard let id = spotifyId(o["href"] as? String) else { return nil }
            let artists = ((o["artists"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }.joined(separator: ", ")
            return Rec(id: id, title: (o["trackTitle"] as? String) ?? "Unknown", artist: artists)
        }
    }
}
