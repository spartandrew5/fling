import SwiftUI

struct GameDetailView: View {
    let initial: Game
    let model: ScoresModel
    @Environment(FlingController.self) private var flinger

    private var game: Game { model.game(id: initial.id) ?? initial }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Hero(game: game)
                if !game.away.lines.isEmpty || !game.home.lines.isEmpty {
                    LineScore(game: game)
                }
                InfoCard(game: game)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("\(game.away.abbr) @ \(game.home.abbr)")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { FlingBar(game: game) }
    }
}

// MARK: - Hero

private struct Hero: View {
    let game: Game

    var body: some View {
        VStack(spacing: 14) {
            if let note = game.note {
                Text(note)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            HStack(alignment: .center) {
                TeamColumn(team: game.away)
                Spacer(minLength: 0)
                centerBlock
                Spacer(minLength: 0)
                TeamColumn(team: game.home)
            }
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .background {
            ZStack {
                Color(white: 0.08)
                LinearGradient(colors: [game.away.color.opacity(0.75), game.away.color.opacity(0.15)],
                               startPoint: .leading, endPoint: .center)
                LinearGradient(colors: [game.home.color.opacity(0.15), game.home.color.opacity(0.75)],
                               startPoint: .center, endPoint: .trailing)
                    .blendMode(.plusLighter)
                    .opacity(0.9)
                LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.08)))
    }

    @ViewBuilder private var centerBlock: some View {
        VStack(spacing: 6) {
            if game.state == .pre {
                Text(game.date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Text(game.date.formatted(.dateTime.weekday(.wide).month().day()))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
            } else {
                HStack(spacing: 14) {
                    score(game.away)
                    Text("–").font(.system(size: 30, weight: .light)).foregroundStyle(.white.opacity(0.5))
                    score(game.home)
                }
                Text(game.state == .live ? game.status : game.detail)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(game.state == .live ? Color.red : .white.opacity(0.7))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(.black.opacity(0.3)))
                if let s = game.situation, game.state == .live {
                    Text(s).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        .fixedSize()
    }

    private func score(_ t: Team) -> some View {
        Text(t.score)
            .font(.system(size: 46, weight: .bold, design: .rounded))
            .monospacedDigit()
            .contentTransition(.numericText())
            .foregroundStyle(game.isDimmed(t) ? Color.white.opacity(0.55) : Color.white)
    }
}

private struct TeamColumn: View {
    let team: Team

    var body: some View {
        VStack(spacing: 8) {
            TeamLogo(team: team, size: 64)
                .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
            HStack(spacing: 4) {
                if let r = team.rank {
                    Text("\(r)").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                }
                Text(team.short)
                    .font(.system(size: 15, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            if let rec = team.record {
                Text(rec).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.7))
            }
        }
        .frame(width: 92)
    }
}

// MARK: - Line score

private struct LineScore: View {
    let game: Game

    var body: some View {
        let n = max(game.away.lines.count, game.home.lines.count)
        Grid(horizontalSpacing: 0, verticalSpacing: 10) {
            GridRow {
                Text("").gridColumnAlignment(.leading)
                ForEach(0..<n, id: \.self) { i in
                    Text(periodLabel(i)).frame(maxWidth: .infinity)
                }
                Text("T").frame(width: 40)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)

            row(game.away, n)
            row(game.home, n)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(white: 0.09)))
    }

    private func row(_ t: Team, _ n: Int) -> some View {
        GridRow {
            HStack(spacing: 8) {
                TeamLogo(team: t, size: 20)
                Text(t.abbr).font(.system(size: 15, weight: .semibold))
            }
            .frame(width: 80, alignment: .leading)
            ForEach(0..<n, id: \.self) { i in
                Text(i < t.lines.count ? t.lines[i] : "-")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .frame(maxWidth: .infinity)
            }
            Text(t.score)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .frame(width: 40)
        }
    }

    private func periodLabel(_ i: Int) -> String {
        switch game.league.sport {
        case "baseball": return "\(i + 1)"
        case "hockey": return i < 3 ? "\(i + 1)" : "OT"
        case "soccer": return i < 2 ? "\(i + 1)H" : "ET"
        default: return i < 4 ? "\(i + 1)" : (i == 4 ? "OT" : "\(i - 3)OT")
        }
    }
}

// MARK: - Info

private struct InfoCard: View {
    let game: Game

    var body: some View {
        VStack(spacing: 0) {
            if !game.networks.isEmpty {
                InfoRow(symbol: "tv", title: "Watch", value: game.networkText)
            }
            InfoRow(symbol: "calendar", title: "Start", value: game.date.formatted(date: .abbreviated, time: .shortened))
            if let v = game.venue {
                InfoRow(symbol: "mappin.and.ellipse", title: "Venue", value: v)
            }
        }
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(white: 0.09)))
    }
}

private struct InfoRow: View {
    let symbol: String
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 24)
            Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

// MARK: - Fling bar

private struct FlingBar: View {
    let game: Game
    @Environment(FlingController.self) private var flinger

    var body: some View {
        HStack(spacing: 10) {
            ForEach(FlingTarget.allCases) { t in
                let busy = flinger.busyTarget == t && flinger.busyGameID == game.id
                Button { flinger.fling(game, to: t) } label: {
                    HStack(spacing: 8) {
                        if busy {
                            ProgressView().tint(t == .pvm ? .black : .white)
                        } else {
                            Image(systemName: t.symbol)
                        }
                        Text(t.label)
                    }
                    .font(.system(size: 16, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .foregroundStyle(t == .pvm ? Color.black : Color.white)
                    .background {
                        if t == .pvm {
                            Capsule().fill(.white)
                        } else {
                            Capsule().fill(Color(white: 0.2))
                        }
                    }
                }
                .buttonStyle(PressableStyle())
                .disabled(flinger.busyTarget != nil)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 6)
        .background {
            LinearGradient(colors: [.black.opacity(0), .black.opacity(0.9), .black], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @AppStorage(FlingSettings.urlKey) private var haURL = ""
    @AppStorage(FlingSettings.hookKey) private var hook = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(FlingSettings.defaultURL, text: $haURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField(FlingSettings.defaultHook.isEmpty ? "Webhook ID" : "Built in (leave blank)", text: $hook)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Home Assistant")
                } footer: {
                    Text("Leave these blank to use the values built into the app. Flinging only works on your home Wi-Fi.")
                }
                Section("About") {
                    LabeledContent("Scores", value: "ESPN")
                    LabeledContent("Streams", value: "Apple TV app listings")
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
