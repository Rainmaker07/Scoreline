import Foundation

/// The iPhone-only pages of a data source: status line, next match day, team, player, statistics,
/// match page. `League.details` picks one (the scores themselves are `League.source`).
/// What a source doesn't override comes from ESPN.
protocol LeagueDetails: Sendable {
    /// "3 live", "Next: Sat 9 Jan", "Off Season" … for the league menu.
    func status(_ league: League) async -> String?
    /// The first day with a match, `from` or later.
    func nextMatchDay(_ league: League, from: Date) async -> Date?
    func teamPage(_ league: League, id: String) async throws -> TeamPage
    func playerPage(_ league: League, id: String) async throws -> PlayerPage
    /// `group` splits MLB into its two leagues.
    func leaders(_ league: League, group: Int?) async throws -> [LeaderCategory]
    /// Match page of the sources with box scores of this shape.
    func boxDetail(_ league: League, id: String) async throws -> BBL.GameDetail
}

extension LeagueDetails {
    func status(_ league: League) async -> String? { await ESPN.status(league) }
    func nextMatchDay(_ league: League, from: Date) async -> Date? { await ESPN.nextDay(league, from: from) }
    func teamPage(_ league: League, id: String) async throws -> TeamPage { try await ESPN.team(league, id: id) }
    func playerPage(_ league: League, id: String) async throws -> PlayerPage { try await ESPN.player(league, id: id) }
    func leaders(_ league: League, group: Int?) async throws -> [LeaderCategory] { try await ESPN.leaders(league, group: group) }
    func boxDetail(_ league: League, id: String) async throws -> BBL.GameDetail { try await BBL.gameDetail(id) }
}

/// Sources that hand out the whole season: status and next match come from that list.
protocol SeasonDetails: LeagueDetails {}

extension SeasonDetails {
    func status(_ league: League) async -> String? {
        guard let games = try? await league.source.schedule(league) else { return nil }
        let live = games.filter { $0.state == .live }.count
        if live > 0 { return "\(live) live" }
        if let next = games.first(where: { $0.state == .pre && !$0.isCalledOff }) { return "Next: \(Fmt.day(next.date))" }
        return nil
    }

    func nextMatchDay(_ league: League, from: Date) async -> Date? {
        let all = (try? await league.source.schedule(league)) ?? []
        return all.filter { $0.date >= from && !$0.isCalledOff }.map(\.date).min()
    }
}

struct ESPNDetails: LeagueDetails {}

struct OpenLigaDetails: LeagueDetails {
    func status(_ league: League) async -> String? { await OpenLiga.status(league) }
    func nextMatchDay(_ league: League, from: Date) async -> Date? {
        let all = (try? await OpenLiga.games(league)) ?? []
        return all.filter { $0.date >= from }.map(\.date).min()
    }
    func teamPage(_ league: League, id: String) async throws -> TeamPage { try await OpenLiga.team(league, id: id) }
    func leaders(_ league: League, group: Int?) async throws -> [LeaderCategory] { try await OpenLiga.leaders(league) }
}

struct BBLDetails: SeasonDetails {
    func teamPage(_ league: League, id: String) async throws -> TeamPage { try await BBL.team(id) }
    func playerPage(_ league: League, id: String) async throws -> PlayerPage { try await BBL.player(id) }
    func leaders(_ league: League, group: Int?) async throws -> [LeaderCategory] { try await BBL.leaders() }
}

struct EuroLeagueDetails: SeasonDetails {
    func teamPage(_ league: League, id: String) async throws -> TeamPage { try await EuroLeague.team(league, id: id) }
    func playerPage(_ league: League, id: String) async throws -> PlayerPage { try await EuroLeague.player(league, id: id) }
    func leaders(_ league: League, group: Int?) async throws -> [LeaderCategory] { try await EuroLeague.leaders(league) }
    func boxDetail(_ league: League, id: String) async throws -> BBL.GameDetail { try await EuroLeague.gameDetail(league, id: id) }
}

struct TennisDetails: LeagueDetails {
    func status(_ league: League) async -> String? { Slam.statusLine() }
}

struct CyclingDetails: LeagueDetails {
    func status(_ league: League) async -> String? { CyclingService.statusLine() }
}

struct F1Details: LeagueDetails {
    func status(_ league: League) async -> String? { await F1.status() }
}

extension League {
    var details: any LeagueDetails {
        switch provider {
        case .espn: return ESPNDetails()
        case .openliga: return OpenLigaDetails()
        case .bbl: return BBLDetails()
        case .euroleague: return EuroLeagueDetails()
        case .tennis: return TennisDetails()
        case .cycling: return CyclingDetails()
        case .f1: return F1Details()
        }
    }

    func status() async -> String? { await details.status(self) }

    /// The next day after today with a match, for "Next match: …".
    func nextMatchDay() async -> Date? {
        let cal = Calendar.current
        guard let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date())) else { return nil }
        return await details.nextMatchDay(self, from: tomorrow)
    }

    func teamPage(_ id: String) async throws -> TeamPage { try await details.teamPage(self, id: id) }
    func playerPage(_ id: String) async throws -> PlayerPage { try await details.playerPage(self, id: id) }
    func statLeaders(group: Int? = nil) async throws -> [LeaderCategory] { try await details.leaders(self, group: group) }
    func boxDetail(_ id: String) async throws -> BBL.GameDetail { try await details.boxDetail(self, id: id) }
}
