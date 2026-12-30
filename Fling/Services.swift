import Foundation

// MARK: - ESPN scoreboard

enum ESPN {
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd"
        return f
    }()

    static func scoreboard(_ league: League, day: Date) async throws -> [Game] {
        var s = "https://site.api.espn.com/apis/site/v2/sports/\(league.sport)/\(league.path)/scoreboard?dates=\(dayFormatter.string(from: day))"
        if !league.extraQuery.isEmpty { s += "&" + league.extraQuery }
        var req = URLRequest(url: URL(string: s)!)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 15
        let (data, _) = try await URLSession.shared.data(for: req)
        let r = try JSONDecoder().decode(ScoreboardResponse.self, from: data)
        let games = (r.events ?? []).compactMap { Game(event: $0, league: league) }
        return games.sorted { a, b in
            let order: [GameState: Int] = [.live: 0, .pre: 1, .final: 2]
            if a.state != b.state { return order[a.state]! < order[b.state]! }
            return a.date < b.date
        }
    }
}

// MARK: - Apple sporting event lookup

enum FlingError: LocalizedError {
    case noAppleKey, gameNotFound, notConfigured, homeAssistant(Int)
    var errorDescription: String? {
        switch self {
        case .noAppleKey: return "Couldn't reach Apple's listings"
        case .gameNotFound: return "No streaming listing found for this game"
        case .notConfigured: return "Add your Home Assistant webhook in Settings"
        case .homeAssistant(let code): return "Home Assistant answered \(code)"
        }
    }
}

struct AppleEventInfo: Equatable {
    let id: String
    let homeColor: String?
    let awayColor: String?
}

actor AppleEvents {
    static let shared = AppleEvents()

    private var key: String?
    private var cache: [String: AppleEventInfo] = [:]
    private let ua = "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    private func get(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("https://tv.apple.com/us", forHTTPHeaderField: "Referer")
        req.timeoutInterval = 15
        let (data, _) = try await URLSession.shared.data(for: req)
        return data
    }

    private func utsk() async throws -> String {
        if let key { return key }
        let page = String(decoding: try await get(URL(string: "https://tv.apple.com/us")!), as: UTF8.self)
        guard let start = page.range(of: "\"utsk\":\"") else { throw FlingError.noAppleKey }
        let rest = page[start.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { throw FlingError.noAppleKey }
        let k = String(rest[..<end])
        key = k
        return k
    }

    private func search(_ term: String) async throws -> [[String: Any]] {
        var c = URLComponents(string: "https://uts-api.itunes.apple.com/uts/v3/search")!
        c.queryItems = [
            .init(name: "caller", value: "web"), .init(name: "locale", value: "en-US"),
            .init(name: "pfm", value: "appletv"), .init(name: "sf", value: "143441"),
            .init(name: "v", value: "82"), .init(name: "utsk", value: try await utsk()),
            .init(name: "utscf", value: "OjAAAAAAAAA~"), .init(name: "searchTerm", value: term),
        ]
        let data = try await get(c.url!)
        let json = try JSONSerialization.jsonObject(with: data)
        var out: [[String: Any]] = []
        collect(json, into: &out)
        return out
    }

    private func collect(_ o: Any, into out: inout [[String: Any]]) {
        if let d = o as? [String: Any] {
            if (d["type"] as? String) == "SportingEvent", let id = d["id"] as? String, id.hasPrefix("umc.cse.") {
                out.append(d)
                return
            }
            for v in d.values { collect(v, into: &out) }
        } else if let a = o as? [Any] {
            for v in a { collect(v, into: &out) }
        }
    }

    /// Seconds between kickoffs if this Apple event is the same game, else nil.
    private func score(_ ev: [String: Any], _ game: Game) -> Double? {
        let comps = (ev["competitors"] as? [[String: Any]]) ?? []
        let names = comps.map { c in
            ["name", "shortName", "nickname"].compactMap { c[$0] as? String }.joined(separator: " ").lowercased()
        }
        func hit(_ t: Team) -> Bool {
            let full = t.name.lowercased(), loc = t.location.lowercased(), nick = t.nickname.lowercased()
            return names.contains { n in
                n.contains(full) || (n.contains(loc) && (nick.isEmpty || n.contains(nick)))
            }
        }
        guard hit(game.away), hit(game.home) else { return nil }
        if let t = ev["eventTime"] as? [String: Any], let ms = (t["gameKickOffStartTime"] as? NSNumber)?.doubleValue {
            let diff = abs(ms / 1000 - game.date.timeIntervalSince1970)
            return diff < 6 * 3600 ? diff : nil
        }
        return 0
    }

    func eventID(for game: Game) async throws -> String {
        try await info(for: game).id
    }

    func cached(_ game: Game) -> AppleEventInfo? { cache[game.id] }

    func info(for game: Game) async throws -> AppleEventInfo {
        if let hit = cache[game.id] { return hit }
        let terms = [
            "\(game.away.location) \(game.home.location)",
            "\(game.away.name) \(game.home.name)",
            game.home.name,
        ]
        for term in terms {
            let events = try await search(term)
            let best = events.compactMap { ev -> ([String: Any], Double)? in
                guard let s = score(ev, game) else { return nil }
                return (ev, s)
            }.min { $0.1 < $1.1 }
            if let ev = best?.0, let id = ev["id"] as? String {
                let comps = (ev["competitors"] as? [[String: Any]]) ?? []
                let color = { (home: Bool) -> String? in
                    comps.first { ($0["isHome"] as? Bool) == home }?["backgroundColor"] as? String
                }
                let info = AppleEventInfo(id: id, homeColor: color(true), awayColor: color(false))
                cache[game.id] = info
                return info
            }
        }
        throw FlingError.gameNotFound
    }
}

// MARK: - Home Assistant fling

enum FlingTarget: String, CaseIterable, Identifiable {
    case pvm
    case livingRoom = "living_room"

    var id: String { rawValue }
    var label: String { self == .pvm ? "PVM" : "Living Room" }
    var symbol: String { self == .pvm ? "tv" : "appletv.fill" }
}

enum FlingSettings {
    static let urlKey = "haURL"
    static let hookKey = "webhookID"
    static var defaultURL: String { Bundle.main.object(forInfoDictionaryKey: "FlingHAURL") as? String ?? "http://192.168.1.164:8123" }
    static var defaultHook: String { Bundle.main.object(forInfoDictionaryKey: "FlingWebhookID") as? String ?? "" }

    static var url: String {
        let v = UserDefaults.standard.string(forKey: urlKey) ?? ""
        return v.isEmpty ? defaultURL : v
    }
    static var hook: String {
        let v = UserDefaults.standard.string(forKey: hookKey) ?? ""
        return v.isEmpty ? defaultHook : v
    }
}

enum Fling {
    static func send(_ game: Game, to target: FlingTarget) async throws {
        let hook = FlingSettings.hook.trimmingCharacters(in: .whitespaces)
        guard !hook.isEmpty else { throw FlingError.notConfigured }
        let eventID = try await AppleEvents.shared.eventID(for: game)
        var base = FlingSettings.url.trimmingCharacters(in: .whitespaces)
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: "\(base)/api/webhook/\(hook)") else { throw FlingError.notConfigured }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 10
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "link": "https://sports.apple.com/event/\(eventID)",
            "target": target.rawValue,
        ])
        let (_, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw FlingError.homeAssistant(code) }
    }
}
