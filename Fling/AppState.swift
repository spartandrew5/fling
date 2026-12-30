import Foundation
import SwiftUI

@MainActor
@Observable
final class ScoresModel {
    var league: League
    var day: Date = Calendar.current.startOfDay(for: .now)
    var games: [Game] = []
    var isLoading = false
    var errorText: String?

    init(leagueID: String) {
        league = League.with(id: leagueID)
    }

    var taskKey: String { "\(league.id)-\(day.timeIntervalSince1970)" }

    func load(showSpinner: Bool) async {
        if showSpinner { isLoading = true }
        defer { isLoading = false }
        do {
            let fresh = try await ESPN.scoreboard(league, day: day)
            withAnimation(.snappy) {
                games = fresh
                errorText = nil
            }
        } catch is CancellationError {
        } catch {
            if (error as? URLError)?.code == .cancelled { return }
            if games.isEmpty { errorText = error.localizedDescription }
        }
    }

    func refreshLoop() async {
        games = []
        errorText = nil
        await load(showSpinner: true)
        while !Task.isCancelled {
            let seconds: UInt64 = games.contains { $0.state == .live } ? 15 : 60
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            if Task.isCancelled { break }
            await load(showSpinner: false)
        }
    }

    func game(id: String) -> Game? { games.first { $0.id == id } }
}

struct Toast: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let ok: Bool
}

@MainActor
@Observable
final class FlingController {
    var busyTarget: FlingTarget?
    var busyGameID: String?
    var toast: Toast?
    var successTick = 0
    var failTick = 0

    func fling(_ game: Game, to target: FlingTarget) {
        guard busyTarget == nil else { return }
        busyTarget = target
        busyGameID = game.id
        Task {
            do {
                try await Fling.send(game, to: target)
                successTick += 1
                show(Toast(text: "\(game.away.abbr) at \(game.home.abbr) is starting on \(target.label)", ok: true))
            } catch {
                failTick += 1
                show(Toast(text: error.localizedDescription, ok: false))
            }
            busyTarget = nil
            busyGameID = nil
        }
    }

    private func show(_ t: Toast) {
        withAnimation(.spring(duration: 0.4, bounce: 0.3)) { toast = t }
    }

    func dismiss(_ t: Toast) {
        guard toast == t else { return }
        withAnimation(.easeOut(duration: 0.25)) { toast = nil }
    }
}
