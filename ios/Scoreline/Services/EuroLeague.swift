import Foundation

/// EuroLeague from the organiser's public API (api-live.euroleague.net); live scores,
/// box scores and play-by-play from live.euroleague.net.
enum EuroLeague {
    static let base = "https://api-live.euroleague.net"
    static let feed = "https://live.euroleague.net/api"

    static func code(_ league: League) -> String { "E" }

    /// "E2026" for the season that starts in the autumn of 2026.
    static func season(_ league: League, now: Date = Date()) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: now)
        let year = (c.month ?? 1) >= 7 ? (c.year ?? 2026) : (c.year ?? 2027) - 1
        return "\(code(league))\(year)"
    }

    private static func get(_ address: String, maxAge: TimeInterval) async throws -> J {
        guard let url = URL(string: address) else { throw FetchError.parse("Bad address") }
        return try await HTTP.shared.json(url, maxAge: maxAge)
    }

    private static func v2(_ league: League) -> String { "\(base)/v2/competitions/\(code(league))/seasons/\(season(league))" }

    /// "BUTLER, JARED" -> "Jared Butler".
    static func personName(_ raw: String) -> String {
        let parts = raw.components(separatedBy: ", ")
        let ordered = parts.count == 2 ? "\(parts[1]) \(parts[0])" : raw
        return ordered.capitalized
    }

    // MARK: Club names

    /// The organiser writes sponsor, English or shortened names ("B. Munich", "C. Zvezda"): the
    /// clubs' own names instead, by club code.
    static let clubNames: [String: (full: String, short: String)] = [
        "IST": ("Anadolu Efes", "Anadolu Efes"), "MIL": ("Olimpia Milano", "Olimpia Milano"),
        "BES": ("Beşiktaş", "Beşiktaş"), "RED": ("Crvena zvezda", "Crvena zvezda"), "DUB": ("Dubai Basketball", "Dubai"),
        "BAR": ("FC Barcelona", "FC Barcelona"), "MUN": ("FC Bayern München", "Bayern München"),
        "ULK": ("Fenerbahçe", "Fenerbahçe"), "HTA": ("Hapoel Tel Aviv", "Hapoel Tel Aviv"), "BAS": ("Baskonia", "Baskonia"),
        "ASV": ("ASVEL Lyon-Villeurbanne", "ASVEL"), "TEL": ("Maccabi Tel Aviv", "Maccabi Tel Aviv"),
        "OLY": ("Olympiakos", "Olympiakos"), "PAN": ("Panathinaikos", "Panathinaikos"), "PRS": ("Paris Basketball", "Paris Basketball"),
        "PAR": ("Partizan", "Partizan"), "MAD": ("Real Madrid", "Real Madrid"), "PAM": ("Valencia Basket", "Valencia Basket"),
        "VIR": ("Virtus Bologna", "Virtus Bologna"), "ZAL": ("Žalgiris Kaunas", "Žalgiris"), "MCO": ("AS Monaco", "AS Monaco"),
    ]

    static func clubName(_ code: String, _ name: String, _ short: String?) -> (full: String, short: String) {
        clubNames[code] ?? (name, short ?? name)
    }

    // MARK: Games

    private static func side(_ t: J, home: Bool, played: Bool) -> Side {
        let club = t["club"]
        var periods: [String] = []
        if played {
            let p = t["partials"]
            for q in 1...4 { periods.append(p["partials\(q)"].int.map(String.init) ?? "") }
            let extra = p["extraPeriods"].dict
            for key in extra.keys.sorted() { periods.append(extra[key]?.int.map(String.init) ?? "") }
        }
        let names = clubName(club["code"].str, club["name"].str, club["abbreviatedName"].string)
        return Side(id: club["code"].str,
                    name: names.full,
                    short: names.short,
                    abbr: club["tvCode"].string ?? club["code"].str,
                    logo: club["images"]["crest"].url,
                    color: nil, altColor: nil,
                    score: played ? t["score"].int.map(String.init) : nil,
                    winner: nil, record: nil, linescores: periods, isHome: home)
    }

    static func game(_ g: J, league: League) -> Game {
        let played = g["played"].bool ?? false
        var home = side(g["local"], home: true, played: played)
        var away = side(g["road"], home: false, played: played)
        if played, let h = g["local"]["score"].int, let a = g["road"]["score"].int {
            home.winner = h > a
            away.winner = a > h
        }
        let date = ESPNDate.parse(g["utcDate"].string) ?? Date.distantFuture
        var status = played ? (home.linescores.count > 4 ? "Final/OT" : "Final") : ""
        // A day after its date and still not played: moved.
        if !played && date < Date().addingTimeInterval(-86_400) { status = "Postponed" }
        let venue = g["venue"]["name"].string.map { $0.capitalized }
        let note = [g["roundName"].string, venue].compactMap { $0 }.joined(separator: " · ")
        return Game(id: g["gameCode"].str, leagueId: league.id, date: date,
                    state: played ? .post : .pre, statusText: status,
                    home: home, away: away,
                    note: note.isEmpty ? nil : note,
                    broadcast: nil, scorers: [])
    }

    /// The live header of a game; nil before it starts.
    private static func header(_ league: League, game id: String) async -> J? {
        let h = try? await get("\(feed)/Header?gamecode=\(id)&seasoncode=\(season(league))", maxAge: 15)
        return h?["ScoreA"].exists == true ? h : nil
    }

    /// Puts the live score on a game whose start has passed.
    static func apply(_ h: J, to game: Game) -> Game {
        let a = Int(h["ScoreA"].str) ?? h["ScoreA"].int ?? 0
        let b = Int(h["ScoreB"].str) ?? h["ScoreB"].int ?? 0
        let running = h["Live"].bool ?? false
        guard running || a + b > 0 else { return game }
        // Quarter scores in the header are running totals.
        func periods(_ team: String) -> [String] {
            var out: [String] = []
            var before = 0
            for q in 1...4 {
                let total = h["ScoreQuarter\(q)\(team)"].int ?? 0
                if total == 0 { break }
                out.append(String(max(total - before, 0)))
                before = total
            }
            if let extra = h["ScoreExtraTime\(team)"].int, extra > before { out.append(String(extra - before)) }
            return out
        }
        var g = game
        g.home.score = String(a)
        g.away.score = String(b)
        g.home.linescores = periods("A")
        g.away.linescores = periods("B")
        if running {
            g.state = .live
            let played = max(g.home.linescores.count, 1)
            let quarter = h["Quarter"].str.trimmingCharacters(in: .whitespaces)
            let label = quarter.isEmpty ? (played > 4 ? "OT" : "Q\(played)") : quarter
            let clock = h["RemainingPartialTime"].str
            g.statusText = [label, clock == "00:00" ? "" : clock].filter { !$0.isEmpty }.joined(separator: " · ")
        } else {
            g.state = .post
            g.statusText = g.home.linescores.count > 4 ? "Final/OT" : "Final"
            g.home.winner = a > b
            g.away.winner = b > a
        }
        return g
    }

    /// The whole season, with live scores for games that are on.
    static func games(_ league: League) async throws -> [Game] {
        let d = try await get("\(v2(league))/games", maxAge: 600)
        let base = d["data"].array.map { game($0, league: league) }
        let now = Date()
        let out: [Game] = await withTaskGroup(of: (Int, Game).self) { group -> [Game] in
            var result = base
            for (i, g) in base.enumerated() where g.state == .pre && g.date <= now && g.date > now.addingTimeInterval(-4 * 3600) {
                group.addTask {
                    guard let h = await header(league, game: g.id) else { return (i, g) }
                    return (i, apply(h, to: g))
                }
            }
            for await (i, g) in group { result[i] = g }
            return result
        }
        return out.sorted { $0.date < $1.date }
    }

    // MARK: Standings

    /// "W3" from a team's results, newest last.
    private static func streak(_ teamId: String, _ games: [Game]) -> String {
        let results: [Bool] = games.filter { $0.state == .post }.compactMap { g in
            if g.home.id == teamId { return g.home.winner }
            if g.away.id == teamId { return g.away.winner }
            return nil
        }
        guard let last = results.last else { return "" }
        let count = results.reversed().prefix { $0 == last }.count
        return "\(last ? "W" : "L")\(count)"
    }

    static func standings(_ league: League) async throws -> [StandingGroup] {
        let all = (try? await get("\(v2(league))/games", maxAge: 600))?["data"].array ?? []
        let games = all.map { game($0, league: league) }.sorted { $0.date < $1.date }
        let round = all.filter { ($0["played"].bool ?? false) && $0["phaseType"]["code"].str == "RS" }
            .compactMap { $0["round"].int }.max() ?? 1
        let d = try await get("\(base)/v3/competitions/\(code(league))/seasons/\(season(league))/rounds/\(round)/basicstandings", maxAge: 600)
        var order: [String] = []
        var groups: [String: [StandingRow]] = [:]
        for t in d["teams"].array.sorted(by: { ($0["position"].int ?? 99) < ($1["position"].int ?? 99) }) {
            let club = t["club"]
            let won = t["gamesWon"].int ?? 0
            let played = t["gamesPlayed"].int ?? 0
            var pct = String(format: "%.3f", played > 0 ? Double(won) / Double(played) : 0)
            if pct.hasPrefix("0") { pct.removeFirst() }
            let stats: [String: String] = [
                "rank": t["position"].str,
                "playoffSeed": t["position"].str,
                "gamesPlayed": String(played),
                "wins": String(won),
                "losses": t["gamesLost"].str,
                "winPercent": pct,
                "pointsFor": t["pointsFor"].str,
                "pointsAgainst": t["pointsAgainst"].str,
                "differential": t["pointsDifference"].str,
                "Home": t["homeRecord"].str,
                "Road": t["awayRecord"].str,
                "Last Ten Games": t["lastTenRecord"].str,
                "streak": streak(club["code"].str, games),
            ]
            let names = clubName(club["code"].str, club["name"].str, club["abbreviatedName"].string)
            let row = StandingRow(id: club["code"].str, name: names.full, short: names.short,
                                  abbr: club["tvCode"].string ?? club["code"].str,
                                  logo: club["images"]["crest"].url, stats: stats, noteColor: nil, noteText: nil)
            let name = t["groupName"].str
            if groups[name] == nil { order.append(name) }
            groups[name, default: []].append(row)
        }
        return order.sorted().map { name in
            StandingGroup(name: order.count > 1 ? "Group \(name)" : league.name, rows: groups[name] ?? [])
        }
    }
}
