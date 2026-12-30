import Foundation

/// The iPhone-only pages of each data source: status line, team, player, statistics.
extension League {
    /// "3 live", "Next: Sat 9 Jan", "Off Season" … for the league menu.
    func status() async -> String? {
        switch provider {
        case .espn: return await ESPN.status(self)
        case .openliga: return await OpenLiga.status(self)
        case .bbl, .euroleague, .apisports:
            guard let games = try? await source.schedule(self) else { return nil }
            let live = games.filter { $0.state == .live }.count
            if live > 0 { return "\(live) live" }
            if let next = games.first(where: { $0.state == .pre && !$0.isCalledOff }) { return "Next: \(Fmt.day(next.date))" }
            return nil
        case .tennis: return Slam.statusLine()
        case .cycling: return CyclingService.statusLine()
        case .f1: return await F1.status()
        }
    }

    /// The next day after today with a match, for "Next match: …".
    func nextMatchDay() async -> Date? {
        let cal = Calendar.current
        guard let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date())) else { return nil }
        if source.wholeSchedule {
            let all = (try? await source.schedule(self)) ?? []
            return all.filter { $0.date >= tomorrow && !$0.isCalledOff }.map(\.date).min()
        }
        if provider == .openliga {
            let all = (try? await OpenLiga.games(self)) ?? []
            return all.filter { $0.date >= tomorrow }.map(\.date).min()
        }
        return await ESPN.nextDay(self, from: tomorrow)
    }

    func teamPage(_ id: String) async throws -> TeamPage {
        switch provider {
        case .bbl: return try await BBL.team(id)
        case .openliga: return try await OpenLiga.team(self, id: id)
        case .euroleague: return try await EuroLeague.team(self, id: id)
        default: return try await ESPN.team(self, id: id)
        }
    }

    func playerPage(_ id: String) async throws -> PlayerPage {
        switch provider {
        case .bbl: return try await BBL.player(id)
        case .euroleague: return try await EuroLeague.player(self, id: id)
        default: return try await ESPN.player(self, id: id)
        }
    }

    /// `group` splits MLB into its two leagues.
    func statLeaders(group: Int? = nil) async throws -> [LeaderCategory] {
        switch provider {
        case .bbl: return try await BBL.leaders()
        case .openliga: return try await OpenLiga.leaders(self)
        case .euroleague: return try await EuroLeague.leaders(self)
        default: return try await ESPN.leaders(self, group: group)
        }
    }

    /// Match page of the sources with box scores of this shape.
    func boxDetail(_ id: String) async throws -> BBL.GameDetail {
        if provider == .euroleague { return try await EuroLeague.gameDetail(self, id: id) }
        if provider == .apisports {
            // No box scores on this source: the header and the quarters are the match page.
            guard let game = try await BCL.games().first(where: { $0.id == id }) else { throw FetchError.parse("Match not available") }
            return BBL.GameDetail(game: game, teamStats: [:], box: [:], coaches: [:], info: [])
        }
        return try await BBL.gameDetail(id)
    }
}
