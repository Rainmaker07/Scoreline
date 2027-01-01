import Foundation

/// EuroLeague team, player, statistics and match pages (iPhone only).
extension EuroLeague {
    private static func fetch(_ address: String, maxAge: TimeInterval) async throws -> J {
        guard let url = URL(string: address) else { throw FetchError.parse("Bad address") }
        return try await HTTP.shared.json(url, maxAge: maxAge)
    }

    private static func seasonBase(_ league: League) -> String {
        "\(base)/v2/competitions/\(code(league))/seasons/\(season(league))"
    }

    /// Season averages of every player.
    static func playerStats(_ league: League) async throws -> [J] {
        let d = try await fetch("\(base)/v3/competitions/\(code(league))/statistics/players/traditional?seasonMode=Single&seasonCode=\(season(league))&statisticMode=perGame&limit=600", maxAge: 3600)
        return d["players"].array
    }

    private static func number(_ j: J) -> Double {
        j.double ?? Double(j.str.replacingOccurrences(of: "%", with: "")) ?? 0
    }

    private static func qualified(_ rows: [J]) -> [J] {
        let most = rows.map { number($0["gamesPlayed"]) }.max() ?? 0
        return rows.filter { number($0["gamesPlayed"]) >= most * 0.4 }
    }

    static func leaders(_ league: League) async throws -> [LeaderCategory] {
        let rows = try await playerStats(league)
        let pool = qualified(rows)
        let games = rows.map { number($0["gamesPlayed"]) }.max() ?? 0
        func category(_ key: String, _ label: String, percent: Bool = false, attempts: (String, Double)? = nil) -> LeaderCategory? {
            var list = pool
            if let a = attempts { list = list.filter { number($0[a.0]) * number($0["gamesPlayed"]) >= a.1 * games } }
            let top = list.sorted { number($0[key]) > number($1[key]) }.prefix(10)
            guard !top.isEmpty else { return nil }
            let entries = top.map { r -> LeaderEntry in
                let p = r["player"]
                return LeaderEntry(name: personName(p["name"].str), athleteId: p["code"].string, position: nil,
                                   team: p["team"]["name"].string.map { clubName(p["team"]["code"].str, $0, nil).full }, teamLogo: p["team"]["imageUrl"].url,
                                   headshot: p["imageUrl"].url,
                                   value: String(format: percent ? "%.1f%%" : "%.1f", number(r[key])), detail: nil)
            }
            return LeaderCategory(name: key, label: label, leaders: entries)
        }
        return [
            category("pointsScored", "Points per game"),
            category("totalRebounds", "Rebounds per game"),
            category("assists", "Assists per game"),
            category("pir", "Performance index"),
            category("steals", "Steals per game"),
            category("blocks", "Blocks per game"),
            category("threePointersMade", "3-pointers per game"),
            category("twoPointersPercentage", "2-point %", percent: true, attempts: ("twoPointersAttempted", 3)),
            category("threePointersPercentage", "3-point %", percent: true, attempts: ("threePointersAttempted", 2)),
            category("freeThrowsPercentage", "Free throw %", percent: true, attempts: ("freeThrowsAttempted", 1.5)),
        ].compactMap { $0 }
    }

    private static func age(_ birth: String?) -> (date: Date, years: Int)? {
        guard let birth else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: String(birth.prefix(10))) else { return nil }
        return (d, Calendar.current.dateComponents([.year], from: d, to: Date()).year ?? 0)
    }

    private static func height(_ cm: Int?) -> String? {
        cm.flatMap { $0 > 0 ? String(format: "%.2f m", Double($0) / 100) : nil }
    }

    static func team(_ league: League, id: String) async throws -> TeamPage {
        let club = try await fetch("\(seasonBase(league))/clubs/\(id)", maxAge: 86_400)
        let games = try await games(league).filter { $0.home.id == id || $0.away.id == id }
        let groups = (try? await standings(league)) ?? []
        let row = groups.flatMap(\.rows).first { $0.id == id }
        let people = (try? await fetch("\(seasonBase(league))/clubs/\(id)/people", maxAge: 3600))?.array ?? []
        let stats = (try? await playerStats(league)) ?? []
        var lines: [String: String] = [:]
        for r in stats {
            lines[r["player"]["code"].str] = String(format: "%.1f PTS · %.1f REB · %.1f AST",
                                                    number(r["pointsScored"]), number(r["totalRebounds"]), number(r["assists"]))
        }
        var seen = Set<String>()
        var roster: [RosterPlayer] = []
        for x in people where x["type"].str == "J" && (x["active"].bool ?? true) {
            let p = x["person"]
            let code = p["code"].str
            guard seen.insert(code).inserted else { continue }
            roster.append(RosterPlayer(id: code, name: personName(p["name"].str),
                                       jersey: x["dorsal"].string, position: x["positionName"].string,
                                       age: age(p["birthDate"].string)?.years, height: height(p["height"].int),
                                       headshot: x["images"]["headshot"].url, group: nil, statLine: lines[code]))
        }
        var info: [InfoRow] = []
        var record: String?
        var standing: String?
        if let row {
            let played = Double(row.stats["gamesPlayed"] ?? "") ?? 0
            if played > 0 {
                info.append(InfoRow(label: "Points per game", value: String(format: "%.1f", (Double(row.stats["pointsFor"] ?? "") ?? 0) / played)))
                info.append(InfoRow(label: "Opp. points per game", value: String(format: "%.1f", (Double(row.stats["pointsAgainst"] ?? "") ?? 0) / played)))
            }
            info.append(InfoRow(label: "Home", value: row.stats["Home"] ?? "–"))
            info.append(InfoRow(label: "Away", value: row.stats["Road"] ?? "–"))
            record = "\(row.stats["wins"] ?? "0")-\(row.stats["losses"] ?? "0")"
            standing = row.stats["rank"].flatMap { Int($0) }.map { "\(BBL.ordinal($0)) in \(league.name)" }
        }
        let form: [String] = games.filter { $0.state == .post }.suffix(5).map { g in
            (g.home.id == id ? g.home.winner : g.away.winner) == true ? "W" : "L"
        }
        return TeamPage(league: league, id: id,
                        name: clubName(id, club["name"].str, nil).full, abbr: club["tvCode"].string ?? id,
                        logo: club["images"]["crest"].url, color: nil,
                        record: record, standing: standing,
                        games: games, roster: roster, stats: info, injuries: [], form: form)
    }

    static func player(_ league: League, id: String) async throws -> PlayerPage {
        let people = (try await fetch("\(seasonBase(league))/people?personType=J", maxAge: 6 * 3600))["data"].array
        let stats = (try? await playerStats(league)) ?? []
        let entry = people.last { $0["person"]["code"].str == id }
        let mine = stats.first { $0["player"]["code"].str == id }
        guard entry != nil || mine != nil else { throw FetchError.parse("Player not found") }
        let p = entry?["person"] ?? J(nil)
        let club = entry?["club"] ?? J(nil)
        var bio: [InfoRow] = []
        func add(_ l: String, _ v: String?) { if let v, !v.isEmpty { bio.append(InfoRow(label: l, value: v)) } }
        add("Position", entry?["positionName"].string)
        add("Number", entry?["dorsal"].string)
        if let born = age(p["birthDate"].string) { add("Born", "\(Fmt.dateYear(born.date)) (age \(born.years))") }
        add("Height", height(p["height"].int))
        add("Weight", p["weight"].int.flatMap { $0 > 0 ? "\($0) kg" : nil })
        add("Nationality", p["country"]["name"].string)

        let pool = qualified(stats)
        func value(_ key: String, _ label: String) -> InfoRow? {
            guard let mine else { return nil }
            let v = number(mine[key])
            let ranked = pool.contains { $0["player"]["code"].str == id }
            let better = pool.filter { key == "turnovers" ? number($0[key]) < v : number($0[key]) > v }.count
            return InfoRow(label: label + " per game", value: String(format: "%.1f", v) + (ranked ? " (\(BBL.ordinal(better + 1)))" : ""))
        }
        let season = [value("pointsScored", "Points"), value("totalRebounds", "Rebounds"), value("assists", "Assists"),
                      value("steals", "Steals"), value("blocks", "Blocks"), value("turnovers", "Turnovers"),
                      value("pir", "Performance index")].compactMap { $0 }
        var tables: [StatTable] = []
        if let mine {
            let labels = ["GP", "MIN", "PTS", "REB", "AST", "STL", "BLK", "2P%", "3P%", "FT%", "PIR"]
            var row: [String] = [String(Int(number(mine["gamesPlayed"]))), String(format: "%.0f", number(mine["minutesPlayed"]))]
            for key in ["pointsScored", "totalRebounds", "assists", "steals", "blocks",
                        "twoPointersPercentage", "threePointersPercentage", "freeThrowsPercentage", "pir"] {
                row.append(String(format: "%.1f", number(mine[key])))
            }
            tables = [StatTable(title: "Season averages", labels: labels, rows: [(name: "Season", values: row)])]
        }
        let team = mine?["player"]["team"] ?? J(nil)
        return PlayerPage(league: league, id: id,
                          name: personName(p["name"].string ?? mine?["player"]["name"].string ?? ""),
                          headshot: entry?["images"]["headshot"].url ?? mine?["player"]["imageUrl"].url,
                          team: (club["name"].string ?? team["name"].string).map { clubName(club["code"].string ?? team["code"].str, $0, nil).full },
                          teamId: club["code"].string ?? team["code"].string,
                          teamLogo: club["images"]["crest"].url ?? team["imageUrl"].url,
                          bio: bio, seasonStats: season, tables: tables, gameLogLabels: [], gameLog: [])
    }

    // MARK: Match page

    static func gameDetail(_ league: League, id: String) async throws -> BBL.GameDetail {
        guard var game = try await games(league).first(where: { $0.id == id }) else { throw FetchError.parse("Game not found") }
        let query = "gamecode=\(id)&seasoncode=\(season(league))"
        let age: TimeInterval = game.state == .post ? 3600 : 15
        let head = try? await fetch("\(feed)/Header?\(query)", maxAge: age)
        if let head, head["ScoreA"].exists, game.state != .post { game = apply(head, to: game) }
        // Nothing to read before the start.
        let started = game.state != .pre
        let score = started ? try? await fetch("\(feed)/Boxscore?\(query)", maxAge: age) : nil
        let pbp = started ? try? await fetch("\(feed)/PlaybyPlay?\(query)", maxAge: age) : nil
        let photos = started ? ((try? await playerStats(league)) ?? []) : []
        var shots: [String: URL] = [:]
        for r in photos { if let u = r["player"]["imageUrl"].url { shots[r["player"]["code"].str] = u } }

        var teamStats: [String: [String: String]] = [:]
        var box: [String: [BBL.BoxPlayer]] = [:]
        var coaches: [String: String] = [:]
        for (i, t) in (score?["Stats"].array ?? []).prefix(2).enumerated() {
            let teamId = i == 0 ? game.home.id : game.away.id
            coaches[teamId] = t["Coach"].string.map(personName)
            let total = t["totr"]
            func n(_ j: J, _ k: String) -> Int { j[k].int ?? 0 }
            func pct(_ made: Int, _ tried: Int) -> String { tried > 0 ? String(format: "%.0f%%", Double(made) * 100 / Double(tried)) : "" }
            teamStats[teamId] = [
                "fieldGoalPct": pct(n(total, "FieldGoalsMade2") + n(total, "FieldGoalsMade3"),
                                    n(total, "FieldGoalsAttempted2") + n(total, "FieldGoalsAttempted3")),
                "threePointFieldGoalPct": pct(n(total, "FieldGoalsMade3"), n(total, "FieldGoalsAttempted3")),
                "freeThrowPct": pct(n(total, "FreeThrowsMade"), n(total, "FreeThrowsAttempted")),
                "totalRebounds": total["TotalRebounds"].str,
                "offensiveRebounds": total["OffensiveRebounds"].str,
                "assists": total["Assistances"].str,
                "steals": total["Steals"].str,
                "blocks": total["BlocksFavour"].str,
                "turnovers": total["Turnovers"].str,
                "fouls": total["FoulsCommited"].str,
                "efficiency": total["Valuation"].str,
            ].filter { !$0.value.isEmpty }
            let players = t["PlayersStats"].array.map { p -> BBL.BoxPlayer in
                let code = String(p["Player_ID"].str.trimmingCharacters(in: .whitespaces).drop { $0 == "P" })
                let minutes = p["Minutes"].str
                let parts = minutes.split(separator: ":").compactMap { Int($0) }
                let played = parts.count == 2 && parts[0] * 60 + parts[1] > 0
                let whole = played ? String(parts[0] + (parts[1] >= 30 ? 1 : 0)) : "0"
                let line: [String] = [
                    whole, p["Points"].str,
                    "\(n(p, "FieldGoalsMade2") + n(p, "FieldGoalsMade3"))-\(n(p, "FieldGoalsAttempted2") + n(p, "FieldGoalsAttempted3"))",
                    "\(n(p, "FieldGoalsMade3"))-\(n(p, "FieldGoalsAttempted3"))",
                    "\(n(p, "FreeThrowsMade"))-\(n(p, "FreeThrowsAttempted"))",
                    p["TotalRebounds"].str, p["Assistances"].str, p["Steals"].str, p["BlocksFavour"].str,
                    p["Turnovers"].str, p["FoulsCommited"].str, p["Plusminus"].str, p["Valuation"].str,
                ]
                let full = personName(p["Player"].str)
                let words = full.split(separator: " ")
                let short = words.count > 1 ? "\(words[0].prefix(1)). " + words.dropFirst().joined(separator: " ") : full
                return BBL.BoxPlayer(id: code, name: short, number: p["Dorsal"].str,
                                     starter: (p["IsStarter"].int ?? 0) == 1, stats: line,
                                     position: "", headshot: shots[code], played: played)
            }
            box[teamId] = players.sorted { ($0.starter ? 0 : 1, -(Int($0.stats[1]) ?? 0)) < ($1.starter ? 0 : 1, -(Int($1.stats[1]) ?? 0)) }
        }

        var info: [InfoRow] = []
        if let v = head?["Stadium"].string, !v.isEmpty { info.append(InfoRow(label: "Venue", value: v.capitalized)) }
        if let s = score?["Attendance"].string, let n = Int(s), n > 0 { info.append(InfoRow(label: "Attendance", value: n.formatted())) }
        let referees = ["Referee1", "Referee2", "Referee3"].compactMap { k -> String? in
            guard let r = head?[k].string, !r.isEmpty else { return nil }
            return personName(r)
        }
        if !referees.isEmpty { info.append(InfoRow(label: "Referees", value: referees.joined(separator: ", "))) }

        let timeline = playByPlay(pbp ?? J(nil), game: game)
        return BBL.GameDetail(game: game, teamStats: teamStats, box: box, coaches: coaches, info: info,
                              plays: timeline.plays, winProb: timeline.points)
    }

    private static func playByPlay(_ d: J, game: Game) -> (plays: [PlayItem], points: [WinPoint]) {
        var plays: [PlayItem] = []
        var points: [WinPoint] = []
        var home = 0, away = 0
        let quarters = ["FirstQuarter", "SecondQuarter", "ThirdQuarter", "ForthQuarter", "ExtraTime"]
        for (index, key) in quarters.enumerated() {
            let period = index + 1
            for (n, a) in d[key].array.enumerated() {
                let type = a["PLAYTYPE"].str.trimmingCharacters(in: .whitespaces)
                if type == "IN" || type == "OUT" { continue }
                let newHome = a["POINTS_A"].int, newAway = a["POINTS_B"].int
                let scoring = newHome != nil || newAway != nil
                home = newHome ?? home
                away = newAway ?? away
                let who = a["PLAYER"].string.map(personName) ?? ""
                let what = a["PLAYINFO"].str
                let text = who.isEmpty ? what : "\(who): \(what)"
                if text.isEmpty { continue }
                let clock = a["MARKERTIME"].str
                let code = a["CODETEAM"].str.trimmingCharacters(in: .whitespaces)
                let item = PlayItem(id: "\(period)-\(n)", period: period,
                                    periodName: period <= 4 ? "\(period). Quarter" : "Overtime",
                                    periodShort: period <= 4 ? "Q\(period)" : "OT",
                                    clock: clock, text: text, scoring: scoring, teamId: code,
                                    away: away, home: home, groupKey: "\(period)")
                plays.append(item)
                if scoring || points.isEmpty {
                    let parts = clock.split(separator: ":").compactMap { Double($0) }
                    let inPeriod = parts.count == 2 ? parts[0] * 60 + parts[1] : 0
                    let chance = BBL.winChance(margin: home - away, secondsLeft: inPeriod + Double(max(0, 4 - period)) * 600)
                    points.append(WinPoint(id: points.count, away: chance * 100, play: item))
                }
            }
        }
        return (plays, points)
    }
}
