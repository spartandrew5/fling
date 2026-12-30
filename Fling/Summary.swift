import Foundation

// MARK: - Lossy decoding helpers

/// Decodes T if it can, otherwise nil, so one odd element never sinks the whole response.
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

/// Int that may arrive as a number or a string.
struct FlexInt: Decodable {
    let value: Int?
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let i = try? c.decode(Int.self) { value = i }
        else if let d = try? c.decode(Double.self) { value = Int(d) }
        else if let s = try? c.decode(String.self) { value = Int(s) }
        else { value = nil }
    }
}

// MARK: - ESPN summary wire format

struct SummaryResponse: Decodable {
    let boxscore: SBox?
    let standings: SStandings?
    let plays: [Lossy<SPlay>]?
    let drives: SDrives?
    let gameInfo: SGameInfo?
    let header: SHeader?

    enum CodingKeys: String, CodingKey { case boxscore, standings, plays, drives, gameInfo, header }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        boxscore = try? c.decodeIfPresent(SBox.self, forKey: .boxscore)
        standings = try? c.decodeIfPresent(SStandings.self, forKey: .standings)
        plays = try? c.decodeIfPresent([Lossy<SPlay>].self, forKey: .plays)
        drives = try? c.decodeIfPresent(SDrives.self, forKey: .drives)
        gameInfo = try? c.decodeIfPresent(SGameInfo.self, forKey: .gameInfo)
        header = try? c.decodeIfPresent(SHeader.self, forKey: .header)
    }
}

struct SBox: Decodable { let teams: [Lossy<SBoxTeam>]? }
struct SBoxTeam: Decodable { let homeAway: String?; let statistics: [Lossy<SStat>]? }
struct SStat: Decodable { let name: String?; let label: String?; let displayValue: String? }

struct SStandings: Decodable { let groups: [Lossy<SGroup>]? }
struct SGroup: Decodable { let header: String?; let standings: SEntries? }
struct SEntries: Decodable { let entries: [Lossy<SEntry>]? }

struct SEntry: Decodable {
    let teamName: String?
    let id: String?
    let logo: String?
    let stats: [SEntryStat]

    enum CodingKeys: String, CodingKey { case team, id, logo, stats }
    struct TeamObj: Decodable { let displayName: String?; let shortDisplayName: String?; let location: String? }
    struct LogoObj: Decodable { let href: String? }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let s = try? c.decode(String.self, forKey: .team) {
            teamName = s
        } else if let t = try? c.decode(TeamObj.self, forKey: .team) {
            teamName = t.location ?? t.shortDisplayName ?? t.displayName
        } else {
            teamName = nil
        }
        id = try? c.decode(String.self, forKey: .id)
        logo = (try? c.decode([LogoObj].self, forKey: .logo))?.first?.href
        stats = ((try? c.decode([Lossy<SEntryStat>].self, forKey: .stats)) ?? []).compactMap(\.value)
    }
}

struct SEntryStat: Decodable { let name: String?; let abbreviation: String?; let displayValue: String? }

struct SPlay: Decodable {
    let id: String?
    let text: String?
    let awayScore: FlexInt?
    let homeScore: FlexInt?
    let scoringPlay: Bool?
    let period: SPeriod?
    let clock: SClock?
}
struct SPeriod: Decodable { let number: FlexInt?; let displayValue: String? }
struct SClock: Decodable { let displayValue: String? }
struct SDrives: Decodable { let previous: [Lossy<SDrive>]?; let current: SDrive? }
struct SDrive: Decodable { let plays: [Lossy<SPlay>]? }
struct SGameInfo: Decodable { let weather: SWeather? }
struct SWeather: Decodable { let temperature: FlexInt?; let conditionId: String? }
struct SHeader: Decodable { let links: [Lossy<SLink>]? }
struct SLink: Decodable { let href: String? }

// MARK: - App models

struct StatLine: Identifiable, Hashable {
    let id: String
    let label: String
    let away: String
    let home: String

    var awayValue: Double { Double(away.replacingOccurrences(of: "%", with: "")) ?? 0 }
    var homeValue: Double { Double(home.replacingOccurrences(of: "%", with: "")) ?? 0 }
}

struct StandingRow: Identifiable, Hashable {
    let id: String
    let name: String
    let logo: URL?
    let stats: [String: String]   // keyed by stat name
}

struct StandingGroup: Identifiable, Hashable {
    let id: String
    let title: String
    let rows: [StandingRow]
}

struct Play: Identifiable, Hashable {
    let id: String
    let text: String
    let period: String
    let clock: String
    let away: Int?
    let home: Int?
    let scoring: Bool
}

struct GameSummary: Hashable {
    var stats: [StatLine] = []
    var standings: [StandingGroup] = []
    var plays: [Play] = []
    var temperature: Int?
    var conditionID: Int?
    var link: URL?
}

extension GameSummary {
    init(_ r: SummaryResponse) {
        // Team stats: pair away/home by stat name, keep numeric ones.
        let teams = (r.boxscore?.teams ?? []).compactMap(\.value)
        let awayStats = teams.first { $0.homeAway == "away" }?.statistics?.compactMap(\.value) ?? []
        let homeStats = teams.first { $0.homeAway == "home" }?.statistics?.compactMap(\.value) ?? []
        var lines: [StatLine] = []
        for a in awayStats {
            guard let name = a.name, let av = a.displayValue,
                  let h = homeStats.first(where: { $0.name == name }), let hv = h.displayValue else { continue }
            let numeric = { (s: String) in Double(s.replacingOccurrences(of: "%", with: "")) != nil }
            guard numeric(av), numeric(hv) else { continue }
            let l = StatLine(id: name, label: a.label ?? name, away: av, home: hv)
            if l.awayValue == 0 && l.homeValue == 0 { continue }
            lines.append(l)
        }
        stats = Array(lines.prefix(14))

        standings = (r.standings?.groups ?? []).compactMap(\.value).enumerated().map { i, g in
            let rows = (g.standings?.entries ?? []).compactMap(\.value).enumerated().map { j, e in
                var dict: [String: String] = [:]
                for s in e.stats { if let n = s.name, let v = s.displayValue { dict[n] = v } }
                return StandingRow(id: e.id ?? "\(i)-\(j)", name: e.teamName ?? "-", logo: e.logo.flatMap(URL.init(string:)), stats: dict)
            }
            return StandingGroup(id: "\(i)", title: GameSummary.shortTitle(g.header ?? "Standings"), rows: rows)
        }.filter { !$0.rows.isEmpty }

        var raw = (r.plays ?? []).compactMap(\.value)
        if raw.isEmpty, let d = r.drives {
            raw = (d.previous ?? []).compactMap(\.value).flatMap { ($0.plays ?? []).compactMap(\.value) }
            raw += (d.current?.plays ?? []).compactMap(\.value)
        }
        plays = Array(raw.enumerated().compactMap { i, p -> Play? in
            guard let t = p.text, !t.isEmpty else { return nil }
            return Play(id: p.id ?? "\(i)", text: t,
                        period: p.period?.displayValue ?? (p.period?.number?.value.map { "P\($0)" } ?? ""),
                        clock: p.clock?.displayValue ?? "",
                        away: p.awayScore?.value, home: p.homeScore?.value,
                        scoring: p.scoringPlay ?? false)
        }.reversed())

        temperature = r.gameInfo?.weather?.temperature?.value
        conditionID = r.gameInfo?.weather?.conditionId.flatMap { Int($0) }
        link = r.header?.links?.compactMap(\.value).compactMap { $0.href.flatMap(URL.init(string:)) }.first
    }

    /// "2026 Southeastern Conference Standings" -> "Southeastern Conference"
    static func shortTitle(_ s: String) -> String {
        var words = s.split(separator: " ").map(String.init)
        if let f = words.first, f.first?.isNumber == true { words.removeFirst() }
        if words.last == "Standings" { words.removeLast() }
        let t = words.joined(separator: " ")
        let abbreviations = [
            "Southeastern Conference": "SEC", "Atlantic Coast Conference": "ACC", "Big Ten Conference": "Big Ten",
            "Big 12 Conference": "Big 12", "English Premier League": "Table",
        ]
        return abbreviations[t] ?? (t.isEmpty ? "Standings" : t)
    }

    var weatherSymbol: String {
        switch conditionID ?? 0 {
        case 1, 2: return "sun.max.fill"
        case 3...5: return "cloud.sun.fill"
        case 6...8: return "cloud.fill"
        case 11: return "cloud.fog.fill"
        case 12...14, 18: return "cloud.rain.fill"
        case 15...17: return "cloud.bolt.rain.fill"
        case 19...23, 43, 44: return "cloud.snow.fill"
        case 24...29: return "cloud.sleet.fill"
        case 32: return "wind"
        case 33, 34: return "moon.stars.fill"
        case 35...38: return "cloud.moon.fill"
        case 39...42: return "cloud.moon.rain.fill"
        default: return "cloud.fill"
        }
    }
}

extension ESPN {
    static func summary(_ game: Game) async throws -> GameSummary {
        let s = "https://site.api.espn.com/apis/site/v2/sports/\(game.league.sport)/\(game.league.path)/summary?event=\(game.id)"
        var req = URLRequest(url: URL(string: s)!)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 15
        let (data, _) = try await URLSession.shared.data(for: req)
        return GameSummary(try JSONDecoder().decode(SummaryResponse.self, from: data))
    }
}

// MARK: - Short team names for tables ("Man City", not "Manchester City")

actor TeamNames {
    static let shared = TeamNames()
    private var cache: [String: [String: String]] = [:]

    func names(_ league: League) async -> [String: String] {
        if let c = cache[league.id] { return c }
        let url = URL(string: "https://site.api.espn.com/apis/site/v2/sports/\(league.sport)/\(league.path)/teams?limit=1000")!
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sports = root["sports"] as? [[String: Any]],
              let leagues = sports.first?["leagues"] as? [[String: Any]],
              let teams = leagues.first?["teams"] as? [[String: Any]] else { return [:] }
        var out: [String: String] = [:]
        for t in teams {
            guard let team = t["team"] as? [String: Any], let id = team["id"] as? String else { continue }
            out[id] = (team["shortDisplayName"] as? String) ?? (team["location"] as? String)
        }
        cache[league.id] = out
        return out
    }
}
