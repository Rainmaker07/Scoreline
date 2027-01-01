import Foundation

/// 3. Liga from OpenLigaDB (api.openligadb.de, a free community API for German football;
/// ESPN doesn't cover the 3. Liga): matches with goals, the table and top scorers.
enum OpenLiga {
    static let base = "https://api.openligadb.de"

    /// Season year: 2026 for 2026/27 (the season starts in July).
    static var season: Int {
        let c = Calendar.current.dateComponents([.year, .month], from: Date())
        return (c.month ?? 1) >= 7 ? (c.year ?? 2026) : (c.year ?? 2026) - 1
    }

    static func shortcut(_ league: League) -> String { league.id == "bl3" ? "bl3" : league.id }

    // MARK: Matches

    static func matches(_ league: League) async throws -> [J] {
        guard let url = URL(string: "\(base)/getmatchdata/\(shortcut(league))/\(season)") else { return [] }
        // The whole season is one big file: often only while a match is on or about to start.
        let quiet = (quietUntil[league.id] ?? .distantPast) > Date()
        let d = try await HTTP.shared.json(url, maxAge: quiet ? 900 : 30)
        return d.array
    }

    /// No match is on before this time.
    private static let quietUntil = LockedCache<String, Date>()

    private static func noteQuiet(_ league: League, _ games: [Game]) {
        let now = Date()
        let busy = games.contains { g in
            g.state == .live || (g.state == .pre && g.date > now.addingTimeInterval(-4 * 3600) && g.date < now.addingTimeInterval(900))
        }
        let next = games.first { $0.state == .pre && $0.date > now }?.date.addingTimeInterval(-900)
        quietUntil[league.id] = busy ? .distantPast : (next ?? now.addingTimeInterval(3600))
    }

    static func side(_ t: J, score: Int?, home: Bool) -> Side {
        let name = t["teamName"].str
        let short = t["shortName"].string.flatMap { $0.isEmpty ? nil : $0 } ?? name
        let fixed = ClubNames.fix(name: name, short: short, abbr: code(name, short: short))
        return Side(id: t["teamId"].str, name: fixed.name, short: fixed.short, abbr: fixed.abbr,
                    logo: t["teamIconUrl"].url, color: nil, altColor: nil, score: score.map(String.init),
                    winner: nil, record: nil, linescores: [], isHome: home)
    }

    /// "SV Waldhof Mannheim" -> "SVW"-style codes: initials of the club words, else the first letters.
    static func code(_ name: String, short: String) -> String {
        let base = short.isEmpty ? name : short
        let letters = base.uppercased().filter { $0.isLetter }
        return String(letters.prefix(3))
    }

    static func game(_ m: J, league: League) -> Game {
        let kickoff = ESPNDate.parse(m["matchDateTimeUTC"].string) ?? Date()
        let finished = m["matchIsFinished"].bool == true
        let results = m["matchResults"].array
        let started = Date() >= kickoff
        let elapsed = Date().timeIntervalSince(kickoff)
        // Not marked finished well after the end: still live for a while, then finished if anything was recorded.
        let played = !results.isEmpty || !m["goals"].array.isEmpty
        let state: GameState = finished || (elapsed >= 4 * 3600 && played) ? .post : (started && elapsed < 4 * 3600 ? .live : .pre)
        // The latest score is the goal with the most goals in it (the list isn't always in order).
        // While a match runs, "matchResults" only holds the half-time score.
        let total: (J) -> Int = { ($0["scoreTeam1"].int ?? 0) + ($0["scoreTeam2"].int ?? 0) }
        let goals: [J] = m["goals"].array.sorted { total($0) < total($1) }
        let lastGoal = goals.last
        let end = results.first { $0["resultTypeID"].int == 2 }
        let half = results.last
        let halfTotal: Int = (half?["pointsTeam1"].int ?? 0) + (half?["pointsTeam2"].int ?? 0)
        var latest: (Int?, Int?) = (half?["pointsTeam1"].int, half?["pointsTeam2"].int)
        if let goal = lastGoal, half == nil || total(goal) >= halfTotal {
            latest = (goal["scoreTeam1"].int, goal["scoreTeam2"].int)
        }
        if let end { latest = (end["pointsTeam1"].int, end["pointsTeam2"].int) }
        let blank: Int? = state == .live ? 0 : nil
        let s1: Int? = latest.0 ?? blank
        let s2: Int? = latest.1 ?? blank
        var home = side(m["team1"], score: state == .pre ? nil : s1, home: true)
        var away = side(m["team2"], score: state == .pre ? nil : s2, home: false)
        if state == .post, let a = s1, let b = s2 { home.winner = a > b; away.winner = b > a }
        let minute = Int(Date().timeIntervalSince(kickoff) / 60)
        let status: String = state == .post ? "FT" : state == .live ? (minute > 45 && minute < 62 ? "HT" : "\(min(90, minute > 61 ? minute - 15 : minute))'") : ""
        var before = 0
        let scorers: [Scorer] = goals.map { (g: J) -> Scorer in
            // The side whose score went up.
            let first = g["scoreTeam1"].int ?? 0
            let teamId = first > before ? home.id : away.id
            before = first
            var text = "\(g["goalGetterName"].str) \(g["matchMinute"].int.map { "\($0)'" } ?? "")"
            if g["isPenalty"].bool == true { text += " (P)" }
            if g["isOwnGoal"].bool == true { text += " (OG)" }
            return Scorer(teamId: teamId, text: text.trimmingCharacters(in: .whitespaces))
        }
        return Game(id: m["matchID"].str, leagueId: league.id, date: kickoff, state: state, statusText: status,
                    home: home, away: away, note: m["group"]["groupName"].string, broadcast: nil, scorers: scorers)
    }

    /// The whole season (380 matches) read out once, then reused for a few seconds: a list of days
    /// asks for it once per day.
    private static let seasonCache = LockedCache<String, (date: Date, games: [Game])>()

    static func games(_ league: League) async throws -> [Game] {
        if let c = seasonCache[league.id], Date().timeIntervalSince(c.date) < 20 { return c.games }
        let games = try await matches(league).map { game($0, league: league) }.sorted { $0.date < $1.date }
        // Not while showing saved data: that copy may be old.
        if !HTTP.savedOnly {
            seasonCache[league.id] = (Date(), games)
            noteQuiet(league, games)
        }
        return games
    }

    static func games(_ league: League, on date: Date) async throws -> [Game] {
        try await games(league).filter { Calendar.current.isDate($0.date, inSameDayAs: date) }
    }

    static func match(_ league: League, id: String) async throws -> J {
        guard let url = URL(string: "\(base)/getmatchdata/\(id)") else { return J(nil) }
        return try await HTTP.shared.json(url, maxAge: 30)
    }

    // MARK: Table, scorers, status

    static func table(_ league: League) async throws -> [StandingGroup] {
        guard let url = URL(string: "\(base)/getbltable/\(shortcut(league))/\(season)") else { return [] }
        let d = try await HTTP.shared.json(url, maxAge: 300)
        let rows = d.array.enumerated().map { i, t -> StandingRow in
            let name = t["teamName"].str
            let short = t["shortName"].string.flatMap { $0.isEmpty ? nil : $0 } ?? name
            let fixed = ClubNames.fix(name: name, short: short, abbr: code(name, short: short))
            let rank = i + 1
            // 3. Liga: 1-2 promoted, 3 promotion play-off, 17-20 relegated.
            let note: (String?, String?) = rank <= 2 ? ("Promotion", "30d158") : rank == 3 ? ("Promotion playoff", "64d2ff")
                : rank >= 17 ? ("Relegation", "ff453a") : (nil, nil)
            let gd = t["goalDiff"].int ?? 0
            return StandingRow(id: t["teamInfoId"].str, name: fixed.name, short: fixed.short, abbr: fixed.abbr,
                               logo: t["teamIconUrl"].url,
                               stats: ["rank": "\(rank)", "gamesPlayed": t["matches"].str, "wins": t["won"].str,
                                       "ties": t["draw"].str, "losses": t["lost"].str, "points": t["points"].str,
                                       "pointsFor": t["goals"].str, "pointsAgainst": t["opponentGoals"].str,
                                       "pointDifferential": gd > 0 ? "+\(gd)" : "\(gd)"],
                               noteColor: note.1, noteText: note.0)
        }
        return rows.isEmpty ? [] : [StandingGroup(name: "\(league.name) \(season)/\(String(season + 1).suffix(2))", rows: rows)]
    }

    static func leaders(_ league: League) async throws -> [LeaderCategory] {
        guard let url = URL(string: "\(base)/getgoalgetters/\(shortcut(league))/\(season)") else { return [] }
        let d = try await HTTP.shared.json(url, maxAge: 3600)
        let top = d.array.sorted { ($0["goalCount"].int ?? 0) > ($1["goalCount"].int ?? 0) }.prefix(20)
        guard !top.isEmpty else { return [] }
        return [LeaderCategory(name: "goals", label: "Goals", leaders: top.map {
            LeaderEntry(name: $0["goalGetterName"].str, team: nil, teamLogo: nil, headshot: nil,
                        value: $0["goalCount"].str, detail: nil)
        })]
    }

    static func status(_ league: League) async -> String? {
        guard let all = try? await games(league) else { return nil }
        let live = all.filter { $0.state == .live }.count
        if live > 0 { return "\(live) live" }
        if let next = all.first(where: { $0.state == .pre }) {
            return Calendar.current.isDateInToday(next.date) ? "Today \(Fmt.time(next.date))" : "Next: \(Fmt.day(next.date))"
        }
        return nil
    }

    #if !os(watchOS) && !WIDGET
    /// Team page: the club's matches and its table row.
    static func team(_ league: League, id: String) async throws -> TeamPage {
        let all = try await games(league).filter { $0.home.id == id || $0.away.id == id }
        let row = try? await table(league).first?.rows.first { $0.id == id }
        let me = all.first.map { $0.home.id == id ? $0.home : $0.away }
        let form = all.filter { $0.state == .post }.suffix(5).map { g -> String in
            let mine = g.home.id == id ? g.home : g.away, them = g.home.id == id ? g.away : g.home
            let a = Int(mine.score ?? "") ?? 0, b = Int(them.score ?? "") ?? 0
            return a > b ? "W" : a < b ? "L" : "D"
        }
        let s = row?.stats ?? [:]
        let stats = [("Played", "gamesPlayed"), ("Won", "wins"), ("Drawn", "ties"), ("Lost", "losses"),
                     ("Goals for", "pointsFor"), ("Goals against", "pointsAgainst"), ("Points", "points")]
            .compactMap { p in s[p.1].map { InfoRow(label: p.0, value: $0) } }
        return TeamPage(league: league, id: id, name: row?.name ?? me?.name ?? "", abbr: row?.abbr ?? me?.abbr ?? "",
                        logo: row?.logo ?? me?.logo, color: nil,
                        record: s["wins"].map { "\($0)-\(s["ties"] ?? "0")-\(s["losses"] ?? "0")" },
                        standing: s["rank"].map { "\(BBL.ordinal(Int($0) ?? 0)) in \(league.name)" },
                        games: all, roster: [], stats: stats, injuries: [], form: form)
    }
    #endif
}
