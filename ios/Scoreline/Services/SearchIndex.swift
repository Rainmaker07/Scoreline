import Foundation

/// What ESPN's search doesn't find: national teams, 3. Liga, BBL and EuroLeague clubs,
/// tennis players, riders and Formula 1 drivers, searched in the app's own lists.
enum SearchIndex {
    struct Hit: Identifiable {
        let id: String
        let name: String
        let subtitle: String
        let image: URL?
        /// Clubs and countries show their badge, people a round photo.
        var isTeam = true
        let route: Route
    }

    /// "Zürich" is found by "zurich".
    static func matches(_ name: String, _ query: String) -> Bool {
        name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    static func search(_ q: String) async -> [Hit] {
        async let clubs = teams(q)
        async let tennis = tennisPlayers(q)
        async let cycling = riders(q)
        async let racing = drivers(q)
        return await clubs + tennis + cycling + racing
    }

    /// National competitions first, so a country is listed once, under its biggest one.
    private static let teamLeagues = ["wc", "unl", "euro", "afcon", "copa", "fibawc", "bl3", "bbl", "euroleague", "eurocup"]

    private static func teams(_ q: String) async -> [Hit] {
        let found = await withTaskGroup(of: (Int, [StandingRow]).self) { group -> [Int: [StandingRow]] in
            for (i, id) in teamLeagues.enumerated() {
                guard let league = League.byId(id) else { continue }
                group.addTask {
                    if league.source.wholeSchedule || league.provider == .openliga {
                        let tables = try? await league.source.standings(league, divisions: false)
                        return (i, tables?.flatMap(\.rows) ?? [])
                    }
                    return (i, (try? await ESPN.teamList(league)) ?? [])
                }
            }
            var out: [Int: [StandingRow]] = [:]
            for await (i, rows) in group { out[i] = rows }
            return out
        }
        var hits: [Hit] = []
        var seen = Set<String>()
        for (i, id) in teamLeagues.enumerated() {
            guard let league = League.byId(id) else { continue }
            for row in found[i] ?? [] where (matches(row.name, q) || matches(row.short, q)) && seen.insert(league.teamKey(row.id)).inserted {
                hits.append(Hit(id: "\(id)-\(row.id)", name: row.name, subtitle: league.name, image: row.logo,
                                route: .team(leagueId: id, teamId: row.id)))
            }
        }
        return Array(hits.prefix(20))
    }

    private static func tennisPlayers(_ q: String) async -> [Hit] {
        let list = (try? await Tennis.rankings()) ?? []
        return list.filter { matches($0.name, q) }.prefix(6).map {
            Hit(id: "atp-\($0.playerId)", name: $0.name, subtitle: "Tennis · ATP \($0.rank)", image: $0.headshot ?? $0.flag,
                isTeam: false, route: .tennisPlayer(id: $0.playerId, name: $0.name))
        }
    }

    private static func riders(_ q: String) async -> [Hit] {
        let year = Calendar.current.component(.year, from: Date())
        var list = (try? await CyclingRankings.rankings(year))?.riders ?? []
        // Early in a season there is no ranking yet.
        if list.isEmpty { list = (try? await CyclingRankings.rankings(year - 1))?.riders ?? [] }
        return list.filter { matches($0.name, q) }.prefix(6).map {
            Hit(id: "rider-\($0.name)", name: $0.name, subtitle: ["Cycling", $0.team].compactMap { $0 }.joined(separator: " · "),
                image: nil, isTeam: false, route: .rider(name: $0.name))
        }
    }

    private static func drivers(_ q: String) async -> [Hit] {
        let list = (try? await F1.driverStandings()) ?? []
        return list.filter { matches($0.name, q) }.compactMap { s -> Hit? in
            guard let driver = s.driver else { return nil }
            return Hit(id: "f1-\(s.id)", name: s.name, subtitle: "Formula 1 · \(s.team)", image: nil,
                       isTeam: false, route: .f1Driver(driver))
        }
    }
}
