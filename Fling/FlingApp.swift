import SwiftUI

@main
struct FlingApp: App {
    init() {
        URLCache.shared = URLCache(memoryCapacity: 50_000_000, diskCapacity: 300_000_000)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
                .tint(.white)
        }
    }
}

struct RootView: View {
    @AppStorage("leagueID") private var leagueID = "ncaaf"
    @State private var model = ScoresModel(leagueID: UserDefaults.standard.string(forKey: "leagueID") ?? "ncaaf")
    @State private var flinger = FlingController()
    @State private var showSettings = false
    @Namespace private var zoom

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    LeagueBar(selected: Binding(
                        get: { model.league },
                        set: { model.league = $0; leagueID = $0.id }
                    ))
                    .padding(.horizontal, -16)

                    DayStrip(selected: Binding(get: { model.day }, set: { model.day = $0 }))
                        .padding(.horizontal, -16)
                        .padding(.bottom, 4)

                    content
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .background(Color.black.ignoresSafeArea())
            .refreshable { await model.load(showSpinner: false) }
            .navigationTitle("Scores")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .navigationDestination(for: Game.self) { game in
                GameDetailView(initial: game, model: model)
                    .navigationTransition(.zoom(sourceID: game.id, in: zoom))
            }
        }
        .environment(flinger)
        .task(id: model.taskKey) { await model.refreshLoop() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .overlay(alignment: .top) { ToastView(flinger: flinger) }
        .sensoryFeedback(.success, trigger: flinger.successTick)
        .sensoryFeedback(.error, trigger: flinger.failTick)
    }

    @ViewBuilder private var content: some View {
        if model.games.isEmpty {
            Group {
                if model.isLoading {
                    ProgressView().controlSize(.large).padding(.top, 80)
                } else if let err = model.errorText {
                    ContentUnavailableView("Couldn't load scores", systemImage: "wifi.exclamationmark", description: Text(err))
                } else {
                    ContentUnavailableView("No Games", systemImage: "sportscourt", description: Text("Nothing scheduled in \(model.league.name) on this day."))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
        } else {
            ForEach(sections, id: \.0) { title, games in
                SectionHeader(title: title)
                ForEach(games) { game in
                    NavigationLink(value: game) {
                        GameCard(game: game)
                            .matchedTransitionSource(id: game.id, in: zoom) { $0.clipShape(.rect(cornerRadius: 22)) }
                    }
                    .buttonStyle(PressableStyle())
                    .contextMenu {
                        ForEach(FlingTarget.allCases) { t in
                            Button { flinger.fling(game, to: t) } label: { Label("Fling to \(t.label)", systemImage: t.symbol) }
                        }
                    }
                }
            }
        }
    }

    private var sections: [(String, [Game])] {
        let live = model.games.filter { $0.state == .live }
        let pre = model.games.filter { $0.state == .pre }
        let fin = model.games.filter { $0.state == .final }
        return [("Live", live), ("Upcoming", pre), ("Final", fin)].filter { !$0.1.isEmpty }
    }
}

struct SectionHeader: View {
    let title: String
    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 20, weight: .bold))
            if title == "Live" {
                Circle().fill(.red).frame(width: 7, height: 7)
            }
            Spacer()
        }
        .padding(.top, 10)
        .padding(.leading, 4)
    }
}

/// Card press feel: quick shrink and dim like system cards.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .brightness(configuration.isPressed ? -0.04 : 0)
            .animation(.spring(duration: 0.25, bounce: 0.2), value: configuration.isPressed)
    }
}

struct ToastView: View {
    let flinger: FlingController

    var body: some View {
        if let t = flinger.toast {
            HStack(spacing: 10) {
                Image(systemName: t.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(t.ok ? .green : .yellow)
                Text(t.text)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.08)))
            .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
            .padding(.horizontal, 24)
            .padding(.top, 6)
            .transition(.move(edge: .top).combined(with: .opacity))
            .onTapGesture { flinger.dismiss(t) }
            .task(id: t.id) {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                flinger.dismiss(t)
            }
        }
    }
}
