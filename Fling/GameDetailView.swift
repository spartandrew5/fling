import SwiftUI

// MARK: - Pager

/// Full-height cards you swipe between, one per game on the selected day.
struct GameDetailView: View {
    let initial: Game
    let model: ScoresModel
    @State private var currentID: String?
    @Environment(\.dismiss) private var dismiss

    init(initial: Game, model: ScoresModel) {
        self.initial = initial
        self.model = model
        _currentID = State(initialValue: initial.id)
    }

    private var games: [Game] {
        model.games.contains { $0.id == initial.id } ? model.games : [initial]
    }

    var body: some View {
        VStack(spacing: 10) {
            Text(dayTitle)
                .font(.system(size: 17, weight: .semibold))
                .padding(.top, 2)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    ForEach(games) { g in
                        GamePage(game: g, onClose: { dismiss() })
                            .containerRelativeFrame(.horizontal)
                            .id(g.id)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 18, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $currentID)
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .bottom)
        }
        .background(Color.black.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sensoryFeedback(.selection, trigger: currentID)
    }

    private var dayTitle: String {
        let cal = Calendar.current
        if cal.isDateInToday(model.day) { return "Today" }
        if cal.isDateInYesterday(model.day) { return "Yesterday" }
        if cal.isDateInTomorrow(model.day) { return "Tomorrow" }
        return model.day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}

// MARK: - Palette

/// The two colors the card is painted with, in screen order (left, right).
struct Palette: Equatable {
    var left: Color
    var right: Color

    init(game: Game, apple: AppleEventInfo?) {
        func pick(_ team: Team, _ appleHex: String?) -> Color {
            if let h = appleHex, TeamColor.rgb(h) != nil, TeamColor.luminance(h) < 0.85 { return Color(hex: h) }
            return team.color
        }
        let homeC = pick(game.home, apple?.homeColor)
        let awayC = pick(game.away, apple?.awayColor)
        left = game.homeFirst ? homeC : awayC
        right = game.homeFirst ? awayC : homeC
    }
}

// MARK: - One game card

enum DetailTab: String, CaseIterable, Identifiable {
    case stats = "Stats", plays = "Play-By-Play", standings = "Standings"
    var id: String { rawValue }
}

struct GamePage: View {
    let game: Game
    let onClose: () -> Void
    @State private var summary: GameSummary?
    @State private var apple: AppleEventInfo?
    @State private var shortNames: [String: String] = [:]
    @State private var tab: DetailTab = .stats
    @State private var tabChosen = false

    private var palette: Palette { Palette(game: game, apple: apple) }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                topBar
                Header(game: game)
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                if let s = summary {
                    sections(s)
                        .padding(.top, 18)
                } else {
                    ProgressView().tint(.white).padding(.top, 40)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 90)
        }
        .scrollIndicators(.hidden)
        .background(CardBackdrop(palette: palette))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 38, topTrailingRadius: 38, style: .continuous))
        .task(id: game.id) { await loadApple() }
        .task(id: game.id) { shortNames = await TeamNames.shared.names(game.league) }
        .task(id: game.id) { await refresh() }
    }

    private func loadApple() async {
        if let hit = await AppleEvents.shared.cached(game) {
            apple = hit
            return
        }
        if let info = try? await AppleEvents.shared.info(for: game) {
            withAnimation(.easeInOut(duration: 0.5)) { apple = info }
        }
    }

    private func refresh() async {
        while !Task.isCancelled {
            if let s = try? await ESPN.summary(game) {
                withAnimation(.snappy) {
                    summary = s
                    if !tabChosen {
                        tab = defaultTab(s)
                        tabChosen = true
                    }
                }
            }
            guard game.state == .live else { return }
            try? await Task.sleep(nanoseconds: 20_000_000_000)
        }
    }

    private func tabs(_ s: GameSummary) -> [DetailTab] {
        var t: [DetailTab] = []
        if !s.stats.isEmpty { t.append(.stats) }
        if !s.plays.isEmpty { t.append(.plays) }
        if !s.standings.isEmpty { t.append(.standings) }
        return t
    }

    private func defaultTab(_ s: GameSummary) -> DetailTab { tabs(s).first ?? .stats }

    // Grabber, weather and share.
    private var topBar: some View {
        ZStack(alignment: .top) {
            Capsule()
                .fill(.white.opacity(0.3))
                .frame(width: 36, height: 5)
                .padding(.top, 7)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture(perform: onClose)
            HStack {
                if let t = summary?.temperature {
                    HStack(spacing: 6) {
                        Image(systemName: summary?.weatherSymbol ?? "cloud.fill")
                            .symbolRenderingMode(.hierarchical)
                        Text("\(t)°F")
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 13)
                    .frame(height: 36)
                    .background(Capsule().fill(palette.left).brightness(0.06))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                    .transition(.opacity)
                }
                Spacer()
                ShareLink(item: summary?.link ?? URL(string: "https://www.espn.com")!,
                          subject: Text("\(game.first.short) vs \(game.second.short)")) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(palette.right).brightness(0.06))
                        .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 0.8))
                        .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                }
            }
            .padding(.horizontal, 6)
            .padding(.top, 14)
        }
        .frame(height: 56, alignment: .top)
    }

    @ViewBuilder private func sections(_ s: GameSummary) -> some View {
        VStack(spacing: 10) {
            if game.state == .pre {
                // Before kickoff Apple shows panels stacked, no tabs.
                ForEach(s.standings) { g in StandingsPanel(group: g, game: game, names: shortNames) }
                if !s.stats.isEmpty { StatsPanel(game: game, stats: s.stats, palette: palette) }
            } else {
                let available = tabs(s)
                if available.count > 1 {
                    TabStrip(tabs: available, selected: $tab)
                        .padding(.bottom, 6)
                }
                let current = available.contains(tab) ? tab : (available.first ?? .stats)
                switch current {
                case .stats:
                    StatsPanel(game: game, stats: s.stats, palette: palette)
                case .plays:
                    PlaysPanel(plays: s.plays)
                case .standings:
                    ForEach(s.standings) { g in StandingsPanel(group: g, game: game, names: shortNames) }
                }
            }
        }
    }
}

// MARK: - Header

private struct Header: View {
    let game: Game

    var body: some View {
        VStack(spacing: 0) {
            Text(caption)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 48)

            Group {
                if game.state == .pre { preGame } else { scored }
            }
            .padding(.top, 14)

            FlingRow(game: game)
                .padding(.top, game.state == .pre ? 22 : 18)

            if !game.networks.isEmpty {
                Text("Watch on \(game.networks.joined(separator: ", "))")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.top, 10)
            }

            if game.state != .pre, !(game.away.lines.isEmpty && game.home.lines.isEmpty) {
                LineScore(game: game)
                    .padding(.top, 20)
            }
        }
    }

    private var caption: String {
        if let n = game.note { return "\(game.league.fullName) · \(n)" }
        return game.league.fullName
    }

    private var preGame: some View {
        HStack(alignment: .top, spacing: 0) {
            TeamBlock(team: game.first, logo: 66)
            Text(game.date.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
                .frame(maxWidth: .infinity)
                .frame(height: 66)
            TeamBlock(team: game.second, logo: 66)
        }
    }

    private var scored: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 10) {
                BigScore(team: game.first, dim: game.isDimmed(game.first))
                TeamBlock(team: game.first, logo: 32)
            }
            VStack(spacing: 4) {
                HStack(spacing: 5) {
                    if game.state == .live { Circle().fill(.red).frame(width: 6, height: 6) }
                    Text(game.state == .live ? game.status : "Final")
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                if game.state == .live, let s = game.situation {
                    Text(s)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 84)
            VStack(spacing: 10) {
                BigScore(team: game.second, dim: game.isDimmed(game.second))
                TeamBlock(team: game.second, logo: 32)
            }
        }
    }
}

private struct BigScore: View {
    let team: Team
    let dim: Bool

    var body: some View {
        Text(team.score)
            .font(.system(size: 80, weight: .bold).width(.compressed))
            .monospacedDigit()
            .contentTransition(.numericText())
            .foregroundStyle(dim ? Color.white.opacity(0.38) : Color.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(height: 84)
    }
}

private struct TeamBlock: View {
    let team: Team
    let logo: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            TeamLogo(team: team, size: logo)
                .padding(.bottom, logo > 50 ? 14 : 8)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if let r = team.rank {
                    Text("\(r)").foregroundStyle(.white.opacity(0.5))
                }
                Text(team.short)
            }
            .font(.system(size: 17, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            if let rec = team.record {
                Text(rec)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .monospacedDigit()
                    .padding(.top, 2)
            }
        }
        .frame(width: 112)
    }
}

private struct FlingRow: View {
    let game: Game
    @Environment(FlingController.self) private var flinger

    var body: some View {
        HStack(spacing: 10) {
            ForEach(FlingTarget.allCases) { t in
                let busy = flinger.busyTarget == t && flinger.busyGameID == game.id
                Button { flinger.fling(game, to: t) } label: {
                    HStack(spacing: 7) {
                        if busy {
                            ProgressView().tint(.white).controlSize(.small)
                        } else {
                            Image(systemName: t.symbol)
                                .font(.system(size: 15, weight: .semibold))
                        }
                        Text(t.label)
                    }
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .frame(height: 42)
                    .background(Capsule().fill(.white.opacity(0.13)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.8))
                }
                .buttonStyle(PressableStyle())
                .disabled(flinger.busyTarget != nil)
            }
        }
    }
}

private struct LineScore: View {
    let game: Game

    var body: some View {
        let n = max(game.away.lines.count, game.home.lines.count)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("").frame(width: 64, alignment: .leading)
                ForEach(0..<n, id: \.self) { i in
                    Text(periodLabel(i)).frame(maxWidth: .infinity)
                }
                Text("T").frame(maxWidth: .infinity)
            }
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.white.opacity(0.55))
            .padding(.bottom, 10)
            row(game.first, n)
            Rectangle().fill(.white.opacity(0.14)).frame(height: 0.8).padding(.vertical, 10)
            row(game.second, n)
        }
        .padding(.horizontal, 6)
    }

    private func row(_ t: Team, _ n: Int) -> some View {
        HStack(spacing: 0) {
            Text(t.abbr).frame(width: 64, alignment: .leading)
            ForEach(0..<n, id: \.self) { i in
                Text(i < t.lines.count ? t.lines[i] : "-").frame(maxWidth: .infinity)
            }
            Text(t.score).frame(maxWidth: .infinity)
        }
        .font(.system(size: 16, weight: .semibold))
        .monospacedDigit()
    }

    private func periodLabel(_ i: Int) -> String {
        switch game.league.sport {
        case "baseball": return "\(i + 1)"
        case "hockey": return i < 3 ? "\(i + 1)" : "OT"
        case "soccer": return i < 2 ? "\(i + 1)" : "ET"
        default:
            if game.league.id == "ncaam" { return i < 2 ? "\(i + 1)" : "OT" }
            return i < 4 ? "\(i + 1)" : (i == 4 ? "OT" : "\(i - 3)OT")
        }
    }
}

private struct TabStrip: View {
    let tabs: [DetailTab]
    @Binding var selected: DetailTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { t in
                Button {
                    withAnimation(.snappy) { selected = t }
                } label: {
                    Text(t.rawValue)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(selected == t ? Color.white : Color.white.opacity(0.55))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
    }
}

// MARK: - Panels

private struct Panel<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 12) {
            Text(title).font(.system(size: 17, weight: .semibold))
            content
        }
        .padding(.top, 14)
        .padding(.bottom, 12)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.black.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.8))
    }
}

private struct StatsPanel: View {
    let game: Game
    let stats: [StatLine]
    let palette: Palette
    @State private var grown = false

    var body: some View {
        Panel(title: game.state == .pre ? "Season Stats" : "Team Stats") {
            VStack(spacing: 16) {
                ForEach(stats) { s in row(s) }
            }
            .padding(.horizontal, 4)
        }
        .onAppear {
            withAnimation(.spring(duration: 0.8, bounce: 0.12).delay(0.1)) { grown = true }
        }
    }

    private func row(_ s: StatLine) -> some View {
        let l = game.homeFirst ? s.home : s.away
        let r = game.homeFirst ? s.away : s.home
        let lv = game.homeFirst ? s.homeValue : s.awayValue
        let rv = game.homeFirst ? s.awayValue : s.homeValue
        return VStack(spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(l).frame(minWidth: 56, alignment: .leading)
                Spacer()
                Text(s.label)
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer()
                Text(r).frame(minWidth: 56, alignment: .trailing)
            }
            .font(.system(size: 28, weight: .bold).width(.compressed))
            .monospacedDigit()

            GeometryReader { geo in
                let gap: CGFloat = 6
                let usable = geo.size.width - gap
                let total = max(lv + rv, 0.0001)
                let lw = max(5, usable * lv / total) * (grown ? 1 : 0.02)
                let rw = max(5, usable * rv / total) * (grown ? 1 : 0.02)
                HStack(spacing: gap) {
                    Capsule().fill(palette.left).brightness(0.1).frame(width: lw)
                    Spacer(minLength: 0)
                    Capsule().fill(palette.right).brightness(0.1).frame(width: rw)
                }
            }
            .frame(height: 5)
        }
    }
}

private struct PlaysPanel: View {
    let plays: [Play]

    var body: some View {
        Panel(title: "Play-By-Play") {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(plays.prefix(150).enumerated()), id: \.element.id) { i, p in
                    if i > 0 { Rectangle().fill(.white.opacity(0.1)).frame(height: 0.8) }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text([p.period, p.clock].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.55))
                            Spacer()
                            if p.scoring, let a = p.away, let h = p.home {
                                Text("\(a) - \(h)")
                                    .font(.system(size: 16, weight: .bold).width(.condensed))
                                    .monospacedDigit()
                            }
                        }
                        Text(p.text)
                            .font(.system(size: 15, weight: p.scoring ? .semibold : .regular))
                            .foregroundStyle(.white.opacity(p.scoring ? 1 : 0.85))
                    }
                    .padding(.vertical, 10)
                }
            }
            .padding(.horizontal, 4)
        }
    }
}

private struct StandingsPanel: View {
    let group: StandingGroup
    let game: Game
    let names: [String: String]
    @State private var conference = true
    @Namespace private var seg

    private struct Col: Identifiable { let key: String; let title: String; let width: CGFloat; var id: String { key } }

    var body: some View {
        Panel(title: group.title) {
            VStack(spacing: 0) {
                if game.league.isCollege { toggle.padding(.bottom, 12) }
                header
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                    if game.league.id == "epl" && i == 4 {
                        Rectangle().fill(.white.opacity(0.18)).frame(height: 0.8).padding(.horizontal, 6)
                    }
                    row(r, rank: i + 1)
                }
            }
        }
    }

    private var toggle: some View {
        HStack(spacing: 0) {
            ForEach([true, false], id: \.self) { conf in
                Button {
                    withAnimation(.spring(duration: 0.35, bounce: 0.2)) { conference = conf }
                } label: {
                    Text(conf ? "Conference" : "Overall")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background {
                            if conference == conf {
                                Capsule().fill(.white.opacity(0.2)).matchedGeometryEffect(id: "seg", in: seg)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(.black.opacity(0.18)))
        .padding(.horizontal, 6)
        .sensoryFeedback(.selection, trigger: conference)
    }

    private var columns: [Col] {
        if game.league.isCollege {
            return [Col(key: "W", title: "W", width: 40), Col(key: "L", title: "L", width: 40), Col(key: "PCT", title: "PCT", width: 62)]
        }
        switch game.league.sport {
        case "soccer":
            return [Col(key: "gamesPlayed", title: "GP", width: 30), Col(key: "wins", title: "W", width: 28),
                    Col(key: "ties", title: "D", width: 28), Col(key: "losses", title: "L", width: 28),
                    Col(key: "pointDifferential", title: "GD", width: 38), Col(key: "points", title: "PTS", width: 36)]
        case "hockey":
            return [Col(key: "wins", title: "W", width: 36), Col(key: "losses", title: "L", width: 36),
                    Col(key: "otLosses", title: "OTL", width: 42), Col(key: "points", title: "PTS", width: 44)]
        default:
            if game.league.id == "nfl" {
                return [Col(key: "wins", title: "W", width: 34), Col(key: "losses", title: "L", width: 34),
                        Col(key: "ties", title: "T", width: 30), Col(key: "winPercent", title: "PCT", width: 56)]
            }
            return [Col(key: "wins", title: "W", width: 36), Col(key: "losses", title: "L", width: 36),
                    Col(key: "winPercent", title: "PCT", width: 56), Col(key: "gamesBehind", title: "GB", width: 40)]
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text("Team").padding(.leading, 50)
            Spacer()
            ForEach(columns) { c in Text(c.title).frame(width: c.width, alignment: .center) }
        }
        .font(.system(size: 15, weight: .regular))
        .foregroundStyle(.white.opacity(0.55))
        .padding(.horizontal, 6)
        .padding(.bottom, 4)
    }

    private var rows: [StandingRow] {
        guard game.league.isCollege else { return group.rows }
        return group.rows.sorted { a, b in
            let ra = record(a), rb = record(b)
            if pct(ra) != pct(rb) { return pct(ra) > pct(rb) }
            return ra.0 > rb.0
        }
    }

    private func record(_ r: StandingRow) -> (Int, Int) {
        let s = r.stats[conference ? "vs. Conf." : "overall"] ?? "0-0"
        let p = s.split(separator: "-").compactMap { Int($0) }
        return (p.first ?? 0, p.count > 1 ? p[1] : 0)
    }

    private func pct(_ r: (Int, Int)) -> Double {
        r.0 + r.1 == 0 ? 0 : Double(r.0) / Double(r.0 + r.1)
    }

    private func value(_ r: StandingRow, _ key: String) -> String {
        if game.league.isCollege {
            let rec = record(r)
            switch key {
            case "W": return "\(rec.0)"
            case "L": return "\(rec.1)"
            default:
                let p = pct(rec)
                if p >= 1 { return "1.000" }
                return String(format: "%.3f", p).replacingOccurrences(of: "0.", with: ".")
            }
        }
        return r.stats[key] ?? "-"
    }

    private func row(_ r: StandingRow, rank: Int) -> some View {
        let mine = r.id == game.away.id || r.id == game.home.id
        return HStack(spacing: 0) {
            Text("\(rank)")
                .monospacedDigit()
                .frame(width: 24, alignment: .leading)
            AsyncImage(url: r.logo) { phase in
                if let img = phase.image { img.resizable().scaledToFit() } else { Color.clear }
            }
            .frame(width: 22, height: 22)
            .padding(.leading, 2)
            .padding(.trailing, 12)
            Text(names[r.id] ?? r.name)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            ForEach(columns) { c in
                Text(value(r, c.key))
                    .monospacedDigit()
                    .frame(width: c.width, alignment: .center)
            }
        }
        .font(.system(size: 17, weight: mine ? .semibold : .regular))
        .padding(.vertical, 8)
        .padding(.horizontal, 16)
        .background(mine ? Color.white.opacity(0.08) : Color.clear)
        .padding(.horizontal, -10)
    }
}

// MARK: - Backdrop

/// Two team colors meeting in a soft seam, a fine knit texture, and gentle shading.
private struct CardBackdrop: View {
    let palette: Palette

    var body: some View {
        ZStack {
            Color(white: 0.05)
            LinearGradient(
                stops: [
                    .init(color: palette.left, location: 0),
                    .init(color: palette.left, location: 0.36),
                    .init(color: palette.right, location: 0.64),
                    .init(color: palette.right, location: 1),
                ],
                startPoint: UnitPoint(x: 0, y: 0.5), endPoint: UnitPoint(x: 1, y: 0.42)
            )
            .saturation(0.88)
            .brightness(-0.06)
            MeshTexture()
                .blendMode(.overlay)
                .opacity(0.4)
            LinearGradient(colors: [.white.opacity(0.07), .clear, .black.opacity(0.18), .black.opacity(0.42)],
                           startPoint: .top, endPoint: .bottom)
        }
        .animation(.easeInOut(duration: 0.5), value: palette)
        .ignoresSafeArea()
    }
}

private struct MeshTexture: View {
    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 4
            var y: CGFloat = 0
            var row = 0
            while y < size.height {
                var x: CGFloat = row % 2 == 0 ? 0 : step / 2
                while x < size.width {
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.7, height: 1.7)), with: .color(.black.opacity(0.4)))
                    x += step
                }
                y += step * 0.866
                row += 1
            }
        }
        .drawingGroup()
        .allowsHitTesting(false)
    }
}
