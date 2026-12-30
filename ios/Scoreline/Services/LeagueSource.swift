import Foundation

/// What every data source for team sports offers. `League.source` picks one, so screens don't
/// need to know where a league comes from.
protocol LeagueSource: Sendable {
    /// Hands out a whole round or season at once (BBL, EuroLeague) instead of day by day.
    var wholeSchedule: Bool { get }
    /// Everything it hands out at once; only for `wholeSchedule` sources.
    func schedule(_ league: League) async throws -> [Game]
    /// The games of one day; only for day-by-day sources.
    func scoreboard(_ league: League, date: Date) async throws -> [Game]
    func standings(_ league: League, divisions: Bool) async throws -> [StandingGroup]
    /// A club's games and the competitions it plays in.
    func teamGames(_ league: League, id: String) async -> (games: [Game], competitions: [League])
}

extension LeagueSource {
    var wholeSchedule: Bool { false }
    func schedule(_ league: League) async throws -> [Game] { [] }
    func scoreboard(_ league: League, date: Date) async throws -> [Game] { [] }
    func teamGames(_ league: League, id: String) async -> (games: [Game], competitions: [League]) {
        let all = (try? await schedule(league)) ?? []
        return (all.filter { $0.home.id == id || $0.away.id == id }, [league])
    }
}

struct ESPNSource: LeagueSource {
    func scoreboard(_ league: League, date: Date) async throws -> [Game] { try await ESPN.scoreboard(league, date: date) }
    func standings(_ league: League, divisions: Bool) async throws -> [StandingGroup] {
        try await ESPN.standings(league, divisions: divisions)
    }
    func teamGames(_ league: League, id: String) async -> (games: [Game], competitions: [League]) {
        await ESPN.teamGames(league, id: id)
    }
}

struct OpenLigaSource: LeagueSource {
    func scoreboard(_ league: League, date: Date) async throws -> [Game] { try await OpenLiga.games(league, on: date) }
    func standings(_ league: League, divisions: Bool) async throws -> [StandingGroup] { try await OpenLiga.table(league) }
    func teamGames(_ league: League, id: String) async -> (games: [Game], competitions: [League]) {
        let all = (try? await OpenLiga.games(league)) ?? []
        return (all.filter { $0.home.id == id || $0.away.id == id }, [league])
    }
}

struct BBLSource: LeagueSource {
    var wholeSchedule: Bool { true }
    func schedule(_ league: League) async throws -> [Game] { try await BBL.games() }
    func standings(_ league: League, divisions: Bool) async throws -> [StandingGroup] { try await BBL.standings() }
    func teamGames(_ league: League, id: String) async -> (games: [Game], competitions: [League]) {
        var games = (try? await BBL.teamGames(id)) ?? []
        // Club pages lag behind: the current round has the live scores.
        let soon = Date().addingTimeInterval(3600)
        if games.contains(where: { $0.state != .post && $0.date < soon }), let round = try? await BBL.games() {
            games = games.map { g in round.first { $0.id == g.id } ?? g }
        }
        return (games, [league])
    }
}

struct EuroLeagueSource: LeagueSource {
    var wholeSchedule: Bool { true }
    func schedule(_ league: League) async throws -> [Game] { try await EuroLeague.games(league) }
    func standings(_ league: League, divisions: Bool) async throws -> [StandingGroup] { try await EuroLeague.standings(league) }
}

struct BCLSource: LeagueSource {
    var wholeSchedule: Bool { true }
    func schedule(_ league: League) async throws -> [Game] { try await BCL.games() }
    func standings(_ league: League, divisions: Bool) async throws -> [StandingGroup] { try await BCL.standings() }
}

extension League {
    var source: any LeagueSource {
        switch provider {
        case .bbl: return BBLSource()
        case .openliga: return OpenLigaSource()
        case .euroleague: return EuroLeagueSource()
        case .apisports: return BCLSource()
        default: return ESPNSource()
        }
    }
}
