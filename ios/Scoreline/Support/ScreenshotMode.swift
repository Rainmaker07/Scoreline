import Foundation

/// Launch options that open a specific screen, used by the GitHub build to
/// take simulator screenshots. Passed as launch arguments, e.g.
/// `-selectedLeague nba -shotRoute team:nba:13`. They are read from the
/// argument domain only and never stored, so a normal launch is unaffected.
///
/// - `-shotRoute`: `team:<league>:<id>`, `player:<league>:<id>`, `game:<league>`
///   (latest finished game), `nbaCup`, `favorites`, `rider:<name>`,
///   `cyclingTeam:<name>`, `tournament:<name contains>`, `race:<name contains>`
///   `next:<league>` (next match that hasn't started)
/// - `-shotCalendar YES`, `-shotWhatIf YES|table`, `-shotSearch <text>`, `-shotAlerts f1|cycling|tennis`,
///   `-hideScores YES`
/// - `-shotGameTab Lineups`, `-shotTennisTab 1`, `-shotMenu YES`, `-shotSettings YES|<topic>`
/// - `-runDataChecks YES`: run DataChecks, write Documents/data-checks.json, quit.
enum ScreenshotMode {
    static func route(_ spec: String) async -> Route? {
        let parts = spec.split(separator: ":", maxSplits: 2).map(String.init)
        guard let kind = parts.first else { return nil }
        let arg1 = parts.count > 1 ? parts[1] : ""
        let arg2 = parts.count > 2 ? parts[2] : ""
        switch kind {
        case "team": return .team(leagueId: arg1, teamId: arg2)
        case "player": return .player(leagueId: arg1, playerId: arg2)
        case "nbaCup": return .nbaCup
        case "next":
            guard let league = League.byId(arg1) else { return nil }
            let today = Calendar.current.startOfDay(for: Date())
            let days = (0...13).map { Calendar.current.date(byAdding: .day, value: $0, to: today)! }
            let games = (try? await GameFeed.days(league, days)) ?? []
            return games.filter { $0.state == .pre && !$0.isCalledOff }.min { $0.date < $1.date }.map { .game($0) }
        case "favorites": return .favorites
        case "rider": return .rider(name: arg1)
        case "cyclingTeam": return .cyclingTeam(arg1)
        case "game":
            guard let league = League.byId(arg1) else { return nil }
            let today = Calendar.current.startOfDay(for: Date())
            let days = (0...9).map { Calendar.current.date(byAdding: .day, value: -$0, to: today)! }
            let games = league.source.wholeSchedule ? ((try? await league.source.schedule(league)) ?? []) : ((try? await GameFeed.days(league, days)) ?? [])
            return games.last { $0.state == .post }.map { .game($0) }
        case "tournament":
            let year = Calendar.current.component(.year, from: Date())
            let season = (try? await Tennis.season(year)) ?? []
            return season.first { $0.name.localizedCaseInsensitiveContains(arg1) }.map { .tournament($0) }
        case "race":
            let year = Calendar.current.component(.year, from: Date())
            let races = (try? await WorldTour.calendar(year)) ?? []
            return races.first { $0.name.localizedCaseInsensitiveContains(arg1) }.map { .cyclingRace($0) }
        default: return nil
        }
    }
}

/// The alert settings of something followed, opened by `-shotAlerts`.
struct ShotAlerts: Identifiable {
    let id: String
    let title: String
    var competition = false
    var favorite: Favorite? = nil

    /// Follows it (in the simulator of the build only) so the switches show.
    @MainActor static func make(_ what: String, store: AppStore) -> ShotAlerts? {
        switch what {
        case "f1", "cycling":
            store.followedCompetitions.insert(what)
            return ShotAlerts(id: "league:\(what)", title: League.byId(what)?.name ?? what, competition: true)
        case "tennis":
            let f = Favorite(kind: .tennisPlayer, leagueId: "atp", entityId: "shot", name: "Alexander Zverev", abbr: "", logo: nil)
            if store.stored(f) == nil { store.toggle(f) }
            return ShotAlerts(id: f.id, title: f.name, favorite: f)
        default:
            return nil
        }
    }
}
