import Foundation
import SwiftUI

// MARK: - Leagues

struct League: Identifiable, Hashable {
    let id: String
    let name: String
    let sport: String
    let path: String
    let extraQuery: String
    var fullName: String {
        switch id {
        case "ncaaf": return "College Football"
        case "ncaam": return "Men's College Basketball"
        default: return name
        }
    }
    var isCollege: Bool { id == "ncaaf" || id == "ncaam" }

    static let all: [League] = [
        League(id: "ncaaf", name: "NCAAF", sport: "football", path: "college-football", extraQuery: "groups=80"),
        League(id: "nfl", name: "NFL", sport: "football", path: "nfl", extraQuery: ""),
        League(id: "nba", name: "NBA", sport: "basketball", path: "nba", extraQuery: ""),
        League(id: "ncaam", name: "NCAAM", sport: "basketball", path: "mens-college-basketball", extraQuery: "groups=50&limit=300"),
        League(id: "nhl", name: "NHL", sport: "hockey", path: "nhl", extraQuery: ""),
        League(id: "mlb", name: "MLB", sport: "baseball", path: "mlb", extraQuery: ""),
        League(id: "epl", name: "Premier League", sport: "soccer", path: "eng.1", extraQuery: ""),
    ]

    static func with(id: String) -> League { all.first { $0.id == id } ?? all[0] }
}

// MARK: - App models

enum GameState: String, Hashable {
    case pre, live, final
}

struct Team: Hashable {
    let id: String
    let name: String        // "Auburn Tigers"
    let short: String       // "Auburn"
    let abbr: String        // "AUB"
    let location: String    // "Auburn"
    let nickname: String    // "Tigers"
    let logo: URL?
    let colorHex: String
    let altColorHex: String
    let record: String?
    let rank: Int?
    let score: String
    let isWinner: Bool
    let lines: [String]

    var color: Color { Color(hex: TeamColor.pick(colorHex, altColorHex)) }
}

struct Game: Identifiable, Hashable {
    let id: String
    let league: League
    let date: Date
    let state: GameState
    let status: String
    let detail: String
    let away: Team
    let home: Team
    let networks: [String]
    let venue: String?
    let note: String?
    let situation: String?

    var networkText: String { networks.joined(separator: " · ") }

    /// Soccer lists the home side first; US sports list the away team first.
    var homeFirst: Bool { league.sport == "soccer" }
    var first: Team { homeFirst ? home : away }
    var second: Team { homeFirst ? away : home }

    func isDimmed(_ team: Team) -> Bool {
        state == .final && !team.isWinner && (away.isWinner || home.isWinner)
    }
}

// MARK: - ESPN wire format

struct ScoreboardResponse: Decodable { let events: [ESPNEvent]? }

struct ESPNEvent: Decodable {
    let id: String
    let date: String
    let status: ESPNStatus?
    let competitions: [ESPNCompetition]?
}

struct ESPNStatus: Decodable { let type: ESPNStatusType? }
struct ESPNStatusType: Decodable {
    let state: String?
    let detail: String?
    let shortDetail: String?
}

struct ESPNCompetition: Decodable {
    let competitors: [ESPNCompetitor]?
    let broadcasts: [ESPNBroadcast]?
    let venue: ESPNVenue?
    let notes: [ESPNNote]?
    let situation: ESPNSituation?
}

struct ESPNCompetitor: Decodable {
    let homeAway: String?
    let score: String?
    let winner: Bool?
    let team: ESPNTeam?
    let records: [ESPNRecord]?
    let curatedRank: ESPNRank?
    let linescores: [ESPNLineScore]?
}

struct ESPNTeam: Decodable {
    let id: String?
    let displayName: String?
    let shortDisplayName: String?
    let abbreviation: String?
    let location: String?
    let name: String?
    let color: String?
    let alternateColor: String?
    let logo: String?
    let logoDark: String?
}

struct ESPNRecord: Decodable { let summary: String?; let type: String? }
struct ESPNRank: Decodable { let current: Int? }
struct ESPNLineScore: Decodable { let value: Double?; let displayValue: String? }
struct ESPNBroadcast: Decodable { let names: [String]? }
struct ESPNVenue: Decodable { let fullName: String? }
struct ESPNNote: Decodable { let headline: String? }
struct ESPNSituation: Decodable { let downDistanceText: String? }

// MARK: - Mapping

enum ESPNDate {
    private static let formats = ["yyyy-MM-dd'T'HH:mmX", "yyyy-MM-dd'T'HH:mm:ssX", "yyyy-MM-dd'T'HH:mm:ss.SSSX"]
    private static let formatters: [DateFormatter] = formats.map { f in
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX")
        d.dateFormat = f
        return d
    }
    static func parse(_ s: String) -> Date? {
        for f in formatters { if let d = f.date(from: s) { return d } }
        return nil
    }
}

private func nonEmpty(_ s: String?) -> String? {
    guard let s, !s.isEmpty else { return nil }
    return s
}

extension Team {
    init(_ c: ESPNCompetitor) {
        let t = c.team
        let display = t?.displayName ?? "TBD"
        id = t?.id ?? UUID().uuidString
        name = display
        short = t?.shortDisplayName ?? display
        abbr = t?.abbreviation ?? ""
        location = t?.location ?? short
        nickname = t?.name ?? ""
        logo = URL(string: nonEmpty(t?.logoDark) ?? nonEmpty(t?.logo) ?? "")
        colorHex = nonEmpty(t?.color) ?? "3A3A3C"
        altColorHex = nonEmpty(t?.alternateColor) ?? "8E8E93"
        record = c.records?.first(where: { $0.type == "total" })?.summary ?? c.records?.first?.summary
        if let r = c.curatedRank?.current, r > 0, r < 99 { rank = r } else { rank = nil }
        score = c.score ?? ""
        isWinner = c.winner ?? false
        lines = (c.linescores ?? []).map { ls in
            if let d = ls.displayValue { return d }
            if let v = ls.value { return String(Int(v)) }
            return "-"
        }
    }
}

extension Game {
    init?(event e: ESPNEvent, league: League) {
        guard let c = e.competitions?.first, let comps = c.competitors,
              let h = comps.first(where: { $0.homeAway == "home" }),
              let a = comps.first(where: { $0.homeAway == "away" }) else { return nil }
        id = e.id
        self.league = league
        date = ESPNDate.parse(e.date) ?? .now
        switch e.status?.type?.state {
        case "in": state = .live
        case "post": state = .final
        default: state = .pre
        }
        status = e.status?.type?.shortDetail ?? ""
        detail = e.status?.type?.detail ?? status
        away = Team(a)
        home = Team(h)
        var nets: [String] = []
        for b in c.broadcasts ?? [] {
            for n in b.names ?? [] where !nets.contains(n) { nets.append(n) }
        }
        networks = nets
        venue = c.venue?.fullName
        note = c.notes?.first?.headline
        situation = c.situation?.downDistanceText
    }
}

// MARK: - Color

enum TeamColor {
    static func rgb(_ hex: String) -> (Double, Double, Double)? {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt64(s, radix: 16) else { return nil }
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }
    static func luminance(_ hex: String) -> Double {
        guard let (r, g, b) = rgb(hex) else { return 0.2 }
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }
    /// Near-white primaries wash out the card, so fall back to the alternate color.
    static func pick(_ primary: String, _ alt: String) -> String {
        luminance(primary) > 0.82 && luminance(alt) < 0.82 ? alt : primary
    }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        if s.count != 6 { v = 0x3A3A3C }
        self.init(red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }
}
