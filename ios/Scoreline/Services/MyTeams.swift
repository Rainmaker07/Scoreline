import Foundation

/// Today's game for each followed team, or its last result and next game (iPhone and watch).
enum MyTeams {
    static func load(_ favorites: [Favorite]) async -> [Game] {
        // All teams in parallel, then merged in the order they were followed.
        let picks = await withTaskGroup(of: (Int, [Game]).self) { group in
            for (i, f) in favorites.enumerated() {
                group.addTask { (i, await Self.games(for: f)) }
            }
            var byIndex: [Int: [Game]] = [:]
            for await (i, g) in group { byIndex[i] = g }
            return favorites.indices.flatMap { byIndex[$0] ?? [] }
        }
        var out: [Game] = []
        var seen = Set<String>()
        for g in picks where seen.insert(g.id).inserted { out.append(g) }
        return out.sorted { ($0.state.sortRank, $0.date) < ($1.state.sortRank, $1.date) }
    }

    private static func games(for f: Favorite) async -> [Game] {
        do {
            guard let league = f.league else { return [] }
            let games: [Game]
            if league.provider == .bbl {
                games = (try? await BBL.teamGames(f.entityId)) ?? []
            } else {
                games = await ESPN.teamGames(league, id: f.entityId).games
            }
            // Today's games, and last night's that may still be running.
            let now = Date()
            let today = games.filter { g in
                GameFeed.onToday(g) || (g.state == .pre && !g.isCalledOff && g.date < now && g.date > now.addingTimeInterval(-4 * 3600))
            }
            var pick = today
            if pick.isEmpty {
                if let last = games.last(where: { $0.state == .post }) { pick.append(last) }
                if let next = games.first(where: { $0.state != .post && $0.date > Date().addingTimeInterval(-3 * 3600) }) { pick.append(next) }
            }
            // Club pages lag behind too: the current round has the live scores.
            if league.provider == .bbl, pick.contains(where: { $0.state != .post && $0.date < now.addingTimeInterval(3600) }),
               let round = try? await BBL.games() {
                pick = pick.map { g in round.first { $0.id == g.id } ?? g }
            }
            // Team schedules lack records and lag behind live scores: use the
            // scoreboard version of each game when it's within the next week.
            if league.provider == .espn {
                let cal = Calendar.current
                var days = Set<Date>()
                for g in pick where g.state != .post || cal.isDateInToday(g.date) {
                    let d = cal.startOfDay(for: g.date)
                    if d.timeIntervalSinceNow < 8 * 86_400 {
                        days.insert(d)
                        days.insert(cal.date(byAdding: .day, value: -1, to: d)!)
                    }
                }
                // A cup or European game is on that competition's scoreboard, not the league's.
                if !days.isEmpty {
                    var board: [Game] = []
                    for other in Set(pick.map(\.leagueId)).compactMap(League.byId) {
                        board += (try? await GameFeed.days(other, Array(days))) ?? []
                    }
                    pick = pick.map { g in board.first { $0.id == g.id } ?? g }
                }
            }
            return pick
        }
    }
}
