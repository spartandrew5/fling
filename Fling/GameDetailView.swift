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
        VStack(spacing: 12) {
            Text(dayTitle)
                .font(.system(size: 17, weight: .semibold))
                .padding(.top, 4)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    ForEach(games) { g in
                        GamePage(game: g, onClose: { dismiss() })
                            .containerRelativeFrame(.horizontal) { w, _ in w - 28 }
                            .id(g.id)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 14, for: .scrollContent)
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

// MARK: - One game card

enum DetailTab: String, CaseIterable, Identifiable {
    case stats = "Stats", plays = "Play-By-Play", standings = "Standings"
    var id: String { rawValue }
}

struct GamePage: View {
    let game: Game
    let onClose: () -> Void
    @State private var summary: GameSummary?
    @State private var tab: DetailTab = .stats
    @State private var tabChosen = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                topBar
                Header(game: game)
                if let s = summary {
                    sections(s)
                } else {
                    ProgressView().tint(.white).padding(.top, 30)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 80)
        }
        .scrollIndicators(.hidden)
        .background(CardBackdrop(game: game))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 40, topTrailingRadius: 40, style: .continuous))
        .task(id: game.id) { await refresh() }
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

    private func defaultTab(_ s: GameSummary) -> DetailTab {
        let t = tabs(s)
        if game.state == .pre, t.contains(.standings) { return .standings }
        return t.first ?? .stats
    }

    // Grabber, weather and share.
    private var topBar: some View {
        ZStack(alignment: .top) {
            Capsule()
                .fill(.white.opacity(0.35))
                .frame(width: 40, height: 5)
                .padding(.top, 8)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture(perform: onClose)
            HStack {
                if let t = summary?.temperature {
                    HStack(spacing: 6) {
                        Image(systemName: summary?.weatherSymbol ?? "cloud.fill")
                            .symbolRenderingMode(.multicolor)
                        Text("\(t)°F")
                    }
                    .font(.system(size: 16, weight: .semibold))
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .background(Capsule().fill(game.away.color.opacity(0.85)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.22)))
                    .transition(.opacity)
                }
                Spacer()
                ShareLink(item: summary?.link ?? URL(string: "https://www.espn.com")!,
                          subject: Text("\(game.away.short) at \(game.home.short)")) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(game.home.color.opacity(0.85)))
                        .overlay(Circle().strokeBorder(.white.opacity(0.22)))
                }
            }
            .padding(.top, 18)
        }
    }

    @ViewBuilder private func sections(_ s: GameSummary) -> some View {
        let available = tabs(s)
        if available.count > 1 {
            TabStrip(tabs: available, selected: $tab)
        }
        let current = available.contains(tab) ? tab : (available.first ?? .stats)
        Group {
            switch current {
            case .stats:
                StatsPanel(game: game, stats: s.stats)
            case .plays:
                PlaysPanel(plays: s.plays)
            case .standings:
                ForEach(s.standings) { g in StandingsPanel(group: g, game: game) }
            }
        }
        .transition(.opacity)
    }
}

// MARK: - Header

private struct Header: View {
    let game: Game

    var body: some View {
        VStack(spacing: 18) {
            Text(caption)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 50)

            if game.state == .pre { preGame } else { scored }

            FlingRow(game: game)

            if !game.networks.isEmpty {
                Text("Watch on \(game.networks.joined(separator: ", "))")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
            }

            if game.state != .pre, !(game.away.lines.isEmpty && game.home.lines.isEmpty) {
                LineScore(game: game)
            }
        }
    }

    private var caption: String {
        if let n = game.note { return "\(game.league.fullName) · \(n)" }
        return game.league.fullName
    }

    private var preGame: some View {
        HStack(alignment: .top, spacing: 0) {
            TeamBlock(team: game.away, logo: 112)
            Spacer(minLength: 0)
            Text(game.date.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 22, weight: .semibold))
                .padding(.top, 44)
                .fixedSize()
            Spacer(minLength: 0)
            TeamBlock(team: game.home, logo: 112)
        }
    }

    private var scored: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 12) {
                BigScore(team: game.away, dim: game.isDimmed(game.away))
                TeamBlock(team: game.away, logo: 62)
            }
            Spacer(minLength: 0)
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    if game.state == .live { Circle().fill(.red).frame(width: 7, height: 7) }
                    Text(game.state == .live ? game.status : "Final")
                        .font(.system(size: 17, weight: .semibold))
                }
                if game.state == .live, let s = game.situation {
                    Text(s)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                }
            }
            .frame(width: 96)
            .padding(.top, 40)
            Spacer(minLength: 0)
            VStack(spacing: 12) {
                BigScore(team: game.home, dim: game.isDimmed(game.home))
                TeamBlock(team: game.home, logo: 62)
            }
        }
    }
}

private struct BigScore: View {
    let team: Team
    let dim: Bool

    var body: some View {
        Text(team.score)
            .font(.system(size: 92, weight: .bold).width(.compressed))
            .monospacedDigit()
            .contentTransition(.numericText())
            .foregroundStyle(dim ? Color.white.opacity(0.4) : Color.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(height: 96)
    }
}

private struct TeamBlock: View {
    let team: Team
    let logo: CGFloat

    var body: some View {
        VStack(spacing: logo > 80 ? 12 : 8) {
            TeamLogo(team: team, size: logo)
                .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if let r = team.rank {
                    Text("\(r)").foregroundStyle(.white.opacity(0.55))
                }
                Text(team.short)
            }
            .font(.system(size: 21, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            if let rec = team.record {
                Text(rec)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .frame(width: 118)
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
                    HStack(spacing: 8) {
                        if busy {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: t.symbol)
                        }
                        Text(t.label)
                    }
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .frame(height: 54)
                    .background(Capsule().fill(.white.opacity(0.14)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.2)))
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
                Text("").frame(width: 70, alignment: .leading)
                ForEach(0..<n, id: \.self) { i in
                    Text(periodLabel(i)).frame(maxWidth: .infinity)
                }
                Text("T").frame(maxWidth: .infinity)
            }
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(.white.opacity(0.6))
            .padding(.bottom, 12)
            row(game.away, n)
            Rectangle().fill(.white.opacity(0.15)).frame(height: 1).padding(.vertical, 12)
            row(game.home, n)
        }
        .padding(.horizontal, 8)
    }

    private func row(_ t: Team, _ n: Int) -> some View {
        HStack(spacing: 0) {
            Text(t.abbr).frame(width: 70, alignment: .leading)
            ForEach(0..<n, id: \.self) { i in
                Text(i < t.lines.count ? t.lines[i] : "-").frame(maxWidth: .infinity)
            }
            Text(t.score).frame(maxWidth: .infinity)
        }
        .font(.system(size: 17, weight: .semibold))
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
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(selected == t ? Color.white : Color.white.opacity(0.55))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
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
        VStack(spacing: 14) {
            Text(title).font(.system(size: 19, weight: .bold))
            content
        }
        .padding(.vertical, 18)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(.black.opacity(0.16)))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.13)))
    }
}

private struct StatsPanel: View {
    let game: Game
    let stats: [StatLine]
    @State private var grown = false

    var body: some View {
        Panel(title: game.state == .pre ? "Season Stats" : "Team Stats") {
            VStack(spacing: 18) {
                ForEach(stats) { s in row(s) }
            }
        }
        .onAppear {
            withAnimation(.spring(duration: 0.8, bounce: 0.15).delay(0.1)) { grown = true }
        }
    }

    private func row(_ s: StatLine) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text(s.away).frame(minWidth: 60, alignment: .leading)
                Spacer()
                Text(s.label)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer()
                Text(s.home).frame(minWidth: 60, alignment: .trailing)
            }
            .font(.system(size: 32, weight: .bold).width(.compressed))
            .monospacedDigit()

            GeometryReader { geo in
                let gap: CGFloat = 8
                let usable = geo.size.width - gap
                let total = max(s.awayValue + s.homeValue, 0.0001)
                let aw = max(6, usable * s.awayValue / total) * (grown ? 1 : 0.02)
                let hw = max(6, usable * s.homeValue / total) * (grown ? 1 : 0.02)
                HStack(spacing: gap) {
                    Capsule().fill(game.away.color).brightness(0.12).frame(width: aw)
                    Spacer(minLength: 0)
                    Capsule().fill(game.home.color).brightness(0.12).frame(width: hw)
                }
            }
            .frame(height: 6)
        }
    }
}

private struct PlaysPanel: View {
    let plays: [Play]

    var body: some View {
        Panel(title: "Play-By-Play") {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(plays.prefix(150).enumerated()), id: \.element.id) { i, p in
                    if i > 0 { Rectangle().fill(.white.opacity(0.1)).frame(height: 1) }
                    VStack(alignment: .leading, spacing: 5) {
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
                    .padding(.vertical, 11)
                }
            }
        }
    }
}

private struct StandingsPanel: View {
    let group: StandingGroup
    let game: Game
    @State private var conference = true
    @Namespace private var seg

    private struct Col: Identifiable { let key: String; let title: String; let width: CGFloat; var id: String { key } }

    var body: some View {
        Panel(title: group.title) {
            VStack(spacing: 0) {
                if game.league.isCollege { toggle.padding(.bottom, 14) }
                header
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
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
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background {
                            if conference == conf {
                                Capsule().fill(.white.opacity(0.22)).matchedGeometryEffect(id: "seg", in: seg)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Capsule().fill(.black.opacity(0.22)))
        .sensoryFeedback(.selection, trigger: conference)
    }

    private var columns: [Col] {
        if game.league.isCollege {
            return [Col(key: "W", title: "W", width: 36), Col(key: "L", title: "L", width: 36), Col(key: "PCT", title: "PCT", width: 56)]
        }
        switch game.league.sport {
        case "soccer":
            return [Col(key: "gamesPlayed", title: "GP", width: 30), Col(key: "wins", title: "W", width: 28),
                    Col(key: "ties", title: "D", width: 28), Col(key: "losses", title: "L", width: 28),
                    Col(key: "pointDifferential", title: "GD", width: 38), Col(key: "points", title: "PTS", width: 36)]
        case "hockey":
            return [Col(key: "wins", title: "W", width: 36), Col(key: "losses", title: "L", width: 36),
                    Col(key: "otLosses", title: "OTL", width: 40), Col(key: "points", title: "PTS", width: 42)]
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
            Text("Team").padding(.leading, 52)
            Spacer()
            ForEach(columns) { c in Text(c.title).frame(width: c.width, alignment: .trailing) }
        }
        .font(.system(size: 16, weight: .medium))
        .foregroundStyle(.white.opacity(0.6))
        .padding(.bottom, 6)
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
                .frame(width: 22, alignment: .leading)
            AsyncImage(url: r.logo) { phase in
                if let img = phase.image { img.resizable().scaledToFit() } else { Color.clear }
            }
            .frame(width: 26, height: 26)
            .padding(.trailing, 10)
            Text(r.name)
                .fontWeight(mine ? .bold : .regular)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 4)
            ForEach(columns) { c in
                Text(value(r, c.key))
                    .monospacedDigit()
                    .frame(width: c.width, alignment: .trailing)
            }
        }
        .font(.system(size: 17, weight: mine ? .bold : .regular))
        .padding(.vertical, 11)
        .padding(.horizontal, 14)
        .background(mine ? Color.white.opacity(0.09) : Color.clear)
        .padding(.horizontal, -14)
    }
}

// MARK: - Backdrop

/// Two team colors meeting on a diagonal, a fine jersey-mesh texture, darkening toward the bottom.
private struct CardBackdrop: View {
    let game: Game

    var body: some View {
        ZStack {
            Color(white: 0.05)
            LinearGradient(
                stops: [
                    .init(color: game.away.color, location: 0),
                    .init(color: game.away.color, location: 0.3),
                    .init(color: game.home.color, location: 0.7),
                    .init(color: game.home.color, location: 1),
                ],
                startPoint: UnitPoint(x: 0, y: 0.32), endPoint: UnitPoint(x: 1, y: 0.08)
            )
            .opacity(0.9)
            MeshTexture()
                .blendMode(.overlay)
                .opacity(0.55)
            LinearGradient(colors: [.white.opacity(0.06), .clear, .black.opacity(0.28), .black.opacity(0.5)],
                           startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }
}

private struct MeshTexture: View {
    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 5
            var y: CGFloat = 0
            var row = 0
            while y < size.height {
                var x: CGFloat = row % 2 == 0 ? 0 : step / 2
                while x < size.width {
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2.2, height: 2.2)), with: .color(.black.opacity(0.35)))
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
