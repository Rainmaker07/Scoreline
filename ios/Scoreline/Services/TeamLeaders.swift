import Foundation

/// A team's own stat leaders (team pages): from ESPN's player stats of the whole league
/// (filtered to the team), the BBL stats page or the rugby season stats.
enum TeamLeaders {
    struct Leader: Identifiable, Hashable {
        var id: String { category + playerId }
        let category: String
        let name: String
        let playerId: String
        let position: String?
        let headshot: URL?
        let value: String
    }

    static func load(_ league: League, teamId: String, teamName: String) async -> [Leader] {
        switch league.provider {
        case .euroleague:
            guard let rows = try? await EuroLeague.playerStats(league) else { return [] }
            let mine = rows.filter { $0["player"]["team"]["code"].str == teamId }
            return [("pointsScored", "Points"), ("totalRebounds", "Rebounds"), ("assists", "Assists")].compactMap { key, label in
                guard let best = mine.max(by: { ($0[key].double ?? 0) < ($1[key].double ?? 0) }) else { return nil }
                let p = best["player"]
                return Leader(category: label, name: EuroLeague.personName(p["name"].str), playerId: p["code"].str,
                              position: nil, headshot: p["imageUrl"].url, value: String(format: "%.1f", best[key].double ?? 0))
            }
        case .bbl:
            guard let rows = try? await BBL.seasonPlayerRows() else { return [] }
            let mine = rows.filter { r in
                let t = r["seasonTeam"]
                return t["id"].str == teamId || t["teamId"].str == teamId || FotMobMatch.sameTeam(t["name"].str, teamName)
            }
            return [("pointsPerGame", "Points"), ("totalReboundsPerGame", "Rebounds"), ("assistsPerGame", "Assists")].compactMap { key, label in
                guard let best = mine.max(by: { ($0[key].double ?? 0) < ($1[key].double ?? 0) }) else { return nil }
                let p = best["seasonPlayer"]
                return Leader(category: label, name: "\(p["firstName"].str) \(p["lastName"].str)", playerId: p["playerId"].string ?? p["id"].str,
                              position: p["position"].string.map(BBL.positionShort), headshot: p["imageUrl"].url,
                              value: String(format: "%.1f", best[key].double ?? 0))
            }
        default:
            break
        }
        switch league.family {
        case .rugby:
            guard let s = try? await RugbyStats.season(league) else { return [] }
            let mine = s.players.values.filter { $0.teamId == teamId }
            var out: [Leader] = []
            if let t = mine.max(by: { $0.tries < $1.tries }), t.tries > 0 {
                out.append(Leader(category: "Tries", name: t.name, playerId: t.id, position: nil, headshot: nil, value: "\(t.tries)"))
            }
            if let p = mine.max(by: { $0.points < $1.points }), p.points > 0 {
                out.append(Leader(category: "Points", name: p.name, playerId: p.id, position: nil, headshot: nil, value: "\(p.points)"))
            }
            return out
        case .soccer:
            // League top scorers and assisters, filtered to this team.
            guard let cats = try? await league.statLeaders() else { return [] }
            return cats.compactMap { c in
                guard let l = c.leaders.first(where: { FotMobMatch.sameTeam($0.team ?? "", teamName) }) else { return nil }
                return Leader(category: c.label, name: l.name, playerId: l.athleteId ?? "", position: l.position, headshot: l.headshot, value: l.value)
            }
        case .basketball:
            return await byAthlete(league, teamId: teamId, category: "offensive", picks: [("avgPoints", "Points", "%.1f")])
                + byAthlete(league, teamId: teamId, category: "general", picks: [("avgRebounds", "Rebounds", "%.1f")])
                + byAthlete(league, teamId: teamId, category: "offensive", picks: [("avgAssists", "Assists", "%.1f")])
        case .baseball:
            return await byAthlete(league, teamId: teamId, category: "batting",
                                   picks: [("avg", "Batting avg", "%.3f"), ("homeRuns", "Home runs", "%.0f"), ("RBIs", "RBI", "%.0f")], minKey: ("atBats", 100))
                + byAthlete(league, teamId: teamId, category: "pitching",
                            picks: [("ERA", "ERA", "%.2f"), ("strikeouts", "Strikeouts", "%.0f")], lowerIsBetter: ["ERA"], minKey: ("innings", 40))
        default:
            return []
        }
    }

    /// Best player of the team per stat, from ESPN's league-wide player stats.
    private static func byAthlete(_ league: League, teamId: String, category: String, picks: [(String, String, String)],
                                  lowerIsBetter: Set<String> = [], minKey: (String, Double)? = nil) async -> [Leader] {
        guard let path = league.espn,
              let url = URL(string: "\(ESPN.common)/\(path)/statistics/byathlete?category=\(category)&seasontype=2&limit=1000"),
              let d = try? await HTTP.shared.json(url, maxAge: 3600) else { return [] }
        let names = d["categories"].array.first { $0["name"].str == category }?["names"].array.map(\.str) ?? []
        let mine = d["athletes"].array.filter { $0["athlete"]["teamId"].str == teamId }
        func value(_ a: J, _ key: String) -> Double? {
            guard let i = names.firstIndex(of: key) else { return nil }
            let totals = a["categories"].array.first { $0["name"].str == category }?["totals"].array.map(\.str) ?? []
            return i < totals.count ? Double(totals[i]) : nil
        }
        let pool = minKey.map { m in mine.filter { (value($0, m.0) ?? 0) >= m.1 } } ?? mine
        return picks.compactMap { key, label, fmt in
            let ranked = pool.compactMap { a in value(a, key).map { (a, $0) } }
            guard let best = lowerIsBetter.contains(key) ? ranked.min(by: { $0.1 < $1.1 }) : ranked.max(by: { $0.1 < $1.1 }) else { return nil }
            let a = best.0["athlete"]
            return Leader(category: label, name: a["displayName"].str, playerId: a["id"].str,
                          position: a["position"]["abbreviation"].string, headshot: a["headshot"]["href"].url,
                          value: fmt == "%.3f" ? String(format: fmt, best.1).replacingOccurrences(of: "0.", with: ".") : String(format: fmt, best.1))
        }
    }
}
