import Foundation

extension League {
    /// Leagues taken off the list in Edit Leagues: nothing is loaded for them.
    static var removed: Set<String> {
        guard let data = UserDefaults.standard.data(forKey: "hiddenLeagues"),
              let ids = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return Set(ids)
    }
}

/// A club's games from its schedules (shared with the watch app).
extension ESPN {
    /// Every game of a season, from the league's match-day calendar (rugby has no team schedules on ESPN).
    static func seasonGames(_ league: League) async throws -> [Game] {
        guard let path = league.espn, let url = URL(string: "\(site)/\(path)/scoreboard") else { return [] }
        let d = try await HTTP.shared.json(url, maxAge: 3600)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let days = d["leagues"][0]["calendar"].array.compactMap { $0.string.flatMap { f.date(from: String($0.prefix(10))) } }
        return try await GameFeed.days(league, days)
    }

    /// Only a club's games (its schedules), without the table, roster and statistics of `team`.
    static func teamGames(_ league: League, id: String) async -> (games: [Game], competitions: [League]) {
        guard let path = league.espn else { return ([], [league]) }
        if league.family == .rugby {
            let all = (try? await seasonGames(league)) ?? []
            return (all.filter { $0.home.id == id || $0.away.id == id }, [league])
        }
        let base = "\(site)/\(path)/teams/\(id)"
        async let schedJ = HTTP.shared.json(URL(string: "\(base)/schedule")!, maxAge: 300)
        let listed = (try? await schedJ).map { Self.events($0, league) } ?? []

        var games = listed.map { scheduleGame($0, league: league) }
        var competitions: [League] = [league]
        if league.family == .soccer {
            // A club's other competitions are the domestic cup and Europe; a national team's are the other tournaments.
            let country = league.espn?.contains("ger.") == true ? "ger" : league.espn?.contains("eng.") == true ? "eng" : ""
            let removed = League.removed
            let candidates = League.all.filter { other in
                guard other.id != league.id, !removed.contains(other.id), other.teamGroup == league.teamGroup, let p = other.espn else { return false }
                if league.isNationalTeams { return true }
                // Cups only (not the other leagues of the same country).
                return p.contains("uefa") || (!country.isEmpty && p.contains("\(country)."))
                    && !["bl1", "bl2", "bl3", "epl", "champ"].contains(other.id)
            }
            let found = await withTaskGroup(of: (League, [J]).self) { group -> [(League, [J])] in
                for c in candidates {
                    group.addTask {
                        guard let p = c.espn else { return (c, []) }
                        var evs: [J] = []
                        for suffix in ["", "?fixture=true"] {
                            if let u = URL(string: "\(site)/\(p)/teams/\(id)/schedule\(suffix)"),
                               let j = try? await HTTP.shared.json(u, maxAge: 300) { evs += Self.events(j, c) }
                        }
                        return (c, evs)
                    }
                }
                var out: [(League, [J])] = []
                for await r in group { out.append(r) }
                return out
            }
            if let fx = URL(string: "\(base)/schedule?fixture=true"), let more = try? await HTTP.shared.json(fx, maxAge: 300) {
                games += Self.events(more, league).map { scheduleGame($0, league: league) }
            }
            for (c, evs) in found where !evs.isEmpty {
                competitions.append(c)
                games += evs.map { scheduleGame($0, league: c) }
            }
            competitions.sort { a, b in
                (League.all.firstIndex(of: a) ?? 0) < (League.all.firstIndex(of: b) ?? 0)
            }
        }
        var seen = Set<String>()
        games = games.filter { seen.insert($0.id).inserted }.sorted { $0.date < $1.date }
        return (games, competitions)
    }

    /// Team schedule events have scores as objects instead of strings.
    static func scheduleGame(_ e: J, league: League) -> Game {
        var g = game(e, league: league)
        let cs = e["competitions"][0]["competitors"].array
        for c in cs {
            let score = c["score"]["displayValue"].string ?? c["score"].string
            if c["homeAway"].str == "home" { g.home.score = score } else { g.away.score = score }
            if c["homeAway"].str == "home" { g.home.winner = c["winner"].bool } else { g.away.winner = c["winner"].bool }
        }
        return g
    }
}
