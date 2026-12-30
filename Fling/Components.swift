import SwiftUI

// MARK: - League bar

struct LeagueBar: View {
    @Binding var selected: League
    @Namespace private var pill

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(League.all) { league in
                    let on = league == selected
                    Button {
                        withAnimation(.spring(duration: 0.35, bounce: 0.25)) { selected = league }
                    } label: {
                        Text(league.name)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(on ? .black : .white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background {
                                if on {
                                    Capsule().fill(.white).matchedGeometryEffect(id: "pill", in: pill)
                                } else {
                                    Capsule().fill(Color(white: 0.14))
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: selected)
    }
}

// MARK: - Day strip

struct DayStrip: View {
    @Binding var selected: Date
    private let days: [Date] = {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        return (-7...10).compactMap { cal.date(byAdding: .day, value: $0, to: today) }
    }()

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(days, id: \.self) { day in
                        let on = Calendar.current.isDate(day, inSameDayAs: selected)
                        Button {
                            withAnimation(.snappy) { selected = day }
                        } label: {
                            VStack(spacing: 3) {
                                Text(topLabel(day))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(on ? .white : .secondary)
                                Text(day.formatted(.dateTime.day()))
                                    .font(.system(size: 19, weight: on ? .bold : .medium, design: .rounded))
                                    .foregroundStyle(on ? .black : .white)
                                    .frame(width: 36, height: 36)
                                    .background(Circle().fill(on ? Color.white : Color.clear))
                            }
                            .frame(width: 48)
                        }
                        .buttonStyle(.plain)
                        .id(day)
                    }
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.hidden)
            .onAppear { proxy.scrollTo(selected, anchor: .center) }
            .sensoryFeedback(.selection, trigger: selected)
        }
    }

    private func topLabel(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return "TODAY" }
        return d.formatted(.dateTime.weekday(.abbreviated)).uppercased()
    }
}

// MARK: - Team logo

struct TeamLogo: View {
    let team: Team
    var size: CGFloat = 30

    var body: some View {
        AsyncImage(url: team.logo, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit()
            } else {
                Circle()
                    .fill(team.color.opacity(0.5))
                    .overlay(
                        Text(team.abbr.prefix(3))
                            .font(.system(size: size * 0.3, weight: .bold))
                            .foregroundStyle(.white.opacity(0.8))
                    )
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Game card

struct GameCard: View {
    let game: Game

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 12) {
                TeamRow(team: game.first, game: game)
                TeamRow(team: game.second, game: game)
            }
            Rectangle()
                .fill(.white.opacity(0.08))
                .frame(width: 1)
                .padding(.vertical, 4)
            StatusColumn(game: game)
                .frame(width: 78, alignment: .leading)
        }
        .padding(.vertical, 16)
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .background { CardBackground(game: game) }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(.white.opacity(0.06))
        )
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct TeamRow: View {
    let team: Team
    let game: Game

    var body: some View {
        HStack(spacing: 12) {
            TeamLogo(team: team, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if let r = team.rank {
                        Text("\(r)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    Text(team.short)
                        .font(.system(size: 17, weight: .semibold))
                        .lineLimit(1)
                }
                if let rec = team.record {
                    Text(rec)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            if game.state != .pre {
                Text(team.score)
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(game.isDimmed(team) ? Color.secondary : Color.white)
            }
        }
        .opacity(game.isDimmed(team) ? 0.75 : 1)
    }
}

struct StatusColumn: View {
    let game: Game

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch game.state {
            case .pre:
                Text(game.date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 15, weight: .semibold))
            case .live:
                Text(game.status)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.red)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if let s = game.situation {
                    Text(s)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            case .final:
                Text(game.status)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if !game.networks.isEmpty {
                Text(game.networkText)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
    }
}

struct CardBackground: View {
    let game: Game

    var body: some View {
        let strength = game.state == .live ? 0.34 : 0.18
        ZStack {
            Color(white: 0.09)
            LinearGradient(
                colors: [game.first.color.opacity(strength), .clear, game.second.color.opacity(strength * 0.7)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        }
    }
}
