import Foundation
import UIKit

/// Live checks of every data source and parser the app depends on.
///
/// They run against the real services (ESPN, easycredit-bbl.de, Wikipedia,
/// FotMob), so a change on their side shows up as a failed check instead of
/// an empty screen. Run from Settings → Data sources, and on every GitHub build
/// (launch argument `-runDataChecks`, results written to Documents/data-checks.json).
struct DataCheckResult: Codable, Identifiable, Hashable {
    var id: String { group + "/" + name }
    let group: String
    let name: String
    let ok: Bool
    let detail: String
    let seconds: Double
}

struct DataCheckFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum DataChecks {
    struct Check {
        let group: String
        let name: String
        let run: () async throws -> String
    }

    static var all: [Check] {
        var checks: [Check] = []
        func add(_ group: String, _ name: String, _ run: @escaping () async throws -> String) {
            checks.append(Check(group: group, name: name, run: run))
        }

        // MARK: ESPN, every league
        for l in League.all where l.provider == .espn {
            if l.isCup {
                add("ESPN", "\(l.short) rounds") {
                    let rounds = try await ESPN.cupRounds(l)
                    try dcExpect(!rounds.isEmpty, "no rounds in the calendar")
                    let days = rounds.flatMap { ESPN.matchDays($0) }
                    try dcExpect(!days.isEmpty, "round labels no longer parse into match days")
                    let wrong = rounds.filter { r in
                        guard let first = ESPN.matchDays(r).first else { return false }
                        return first < r.start.addingTimeInterval(-8 * 86_400) || first > r.end.addingTimeInterval(86_400)
                    }
                    try dcExpect(wrong.isEmpty, "days outside the round: " + wrong.map(\.label).joined(separator: ", "))
                    return "\(rounds.count) rounds"
                }
            } else if l.hasStandings && l.id != "fibawc" {
                add("ESPN", "\(l.short) standings") {
                    let groups = try await ESPN.standings(l, divisions: false)
                    let rows = groups.flatMap(\.rows)
                    try dcExpect(rows.count >= 8, "only \(rows.count) rows")
                    try dcExpect(rows.allSatisfy { !$0.name.isEmpty }, "rows without team names")
                    return "\(groups.count) groups, \(rows.count) teams"
                }
            }
            add("ESPN", "\(l.short) scoreboard") {
                // Off-season leagues may have no games; the request and parse must still work.
                let games = try await GameFeed.days(l, dcDaysBack(2))
                try dcExpect(games.allSatisfy { !$0.home.name.isEmpty && !$0.away.name.isEmpty }, "games without team names")
                return "\(games.count) games in the last 3 days"
            }
        }

        add("ESPN", "FIBA World Cup is the men's") {
            let games = try await GameFeed.days(dcLeague("fibawc"), dcDaysBack(2))
            let women = try await ESPN.standings(dcLeague("fibawc"), divisions: false).flatMap(\.rows).count
            return "\(games.count) games, \(women) table rows (none until the 2027 tournament)"
        }
        for id in ["euroleague"] {
            add("EuroLeague", "\(dcLeague(id).name) games and table") {
                let l = dcLeague(id)
                let games = try await l.source.schedule(l)
                try dcExpect(games.count > 50, "only \(games.count) games")
                try dcExpect(games.allSatisfy { !$0.home.name.isEmpty && !$0.away.name.isEmpty }, "games without team names")
                try dcExpect(games.allSatisfy { $0.date < Date.distantFuture }, "games without a date")
                let groups = try await l.source.standings(l, divisions: false)
                let rows = groups.flatMap(\.rows)
                try dcExpect(rows.count >= 18, "only \(rows.count) table rows")
                return "\(games.count) games, \(rows.count) teams in \(groups.count) group(s), leader \(rows.first?.short ?? "?")"
            }
        }
        add("EuroLeague", "Leaders, team, player and box score") {
            let l = dcLeague("euroleague")
            let leaders = try await l.statLeaders()
            try dcExpect(leaders.count >= 5, "only \(leaders.count) leader categories")
            let games = try await l.source.schedule(l)
            guard let last = games.last(where: { $0.state == .post }) else { return "no finished game yet" }
            let team = try await l.teamPage(last.home.id)
            try dcExpect(team.roster.count >= 8, "roster of \(team.name): \(team.roster.count)")
            try dcExpect(!team.games.isEmpty, "no games for \(team.name)")
            let id = leaders.first?.leaders.first?.athleteId ?? ""
            let player = try await l.playerPage(id)
            try dcExpect(!player.seasonStats.isEmpty, "no stats for \(player.name)")
            let box = try await l.boxDetail(last.id)
            let players = box.box.values.reduce(0) { $0 + $1.count }
            try dcExpect(players >= 16, "only \(players) players in the box score")
            try dcExpect(!box.plays.isEmpty, "no play-by-play")
            let total = (box.box[last.home.id] ?? []).reduce(0) { $0 + (Int($1.stats[1]) ?? 0) }
            try dcExpect(String(total) == (last.home.score ?? ""), "box score points \(total) ≠ result \(last.home.score ?? "?")")
            return "\(team.name): \(team.roster.count) players · \(player.name) · \(players) in box, \(box.plays.count) plays"
        }
        add("ESPN", "Next match day") {
            guard let next = await dcLeague("nba").nextMatchDay() else { return "no match scheduled" }
            try dcExpect(next > Date(), "next match day is in the past")
            return "NBA: \(Fmt.day(next))"
        }
        add("ESPN", "NBA results have scores") {
            let games = try await GameFeed.days(dcLeague("nba"), dcDaysBack(6)).filter { $0.state == .post }
            try dcExpect(!games.isEmpty, "no finished games in the last week")
            try dcExpect(games.allSatisfy { !($0.home.score ?? "").isEmpty }, "finished games without scores")
            return "\(games.count) finished games"
        }
        add("ESPN", "Football results have scores") {
            let games = try await GameFeed.days(dcLeague("epl"), dcDaysBack(9)).filter { $0.state == .post }
            try dcExpect(!games.isEmpty, "no finished Premier League games in 10 days")
            try dcExpect(games.allSatisfy { !($0.home.score ?? "").isEmpty }, "finished games without scores")
            return "\(games.count) finished games"
        }
        add("ESPN", "NBA game summary") {
            let g = try await GameFeed.days(dcLeague("nba"), dcDaysBack(6)).first { $0.state == .post }
            guard let g else { throw DataCheckFailure(message: "no finished game to open") }
            let s = try await ESPN.summary(dcLeague("nba"), id: g.id)
            try dcExpect(!s["boxscore"]["players"].array.isEmpty, "box score missing")
            return "\(g.away.abbr) @ \(g.home.abbr): box score OK"
        }
        add("ESPN", "Football match summary") {
            let g = try await GameFeed.days(dcLeague("epl"), dcDaysBack(9)).first { $0.state == .post }
            guard let g else { throw DataCheckFailure(message: "no finished game to open") }
            let s = try await ESPN.summary(dcLeague("epl"), id: g.id)
            try dcExpect(!s["rosters"].array.isEmpty, "lineups missing")
            return "\(g.home.abbr) v \(g.away.abbr): lineups OK"
        }
        for id in ["nba", "mlb", "epl", "bl1"] {
            let l = dcLeague(id)
            add("ESPN", "\(l.short) stat leaders") {
                let cats = try await ESPN.leaders(l)
                try dcExpect(!cats.isEmpty, "no categories")
                try dcExpect(cats.allSatisfy { !$0.leaders.isEmpty }, "empty category")
                return "\(cats.count) categories"
            }
        }
        for (g, label) in [(7, "AL"), (8, "NL")] {
            add("ESPN", "MLB \(label) leaders") {
                let cats = try await ESPN.leaders(dcLeague("mlb"), group: g)
                try dcExpect(cats.count >= 10, "only \(cats.count) categories")
                return "\(cats.count) categories, AVG leader \(cats.first?.leaders.first?.name ?? "?")"
            }
        }
        add("ESPN", "MLB fielding leaders") {
            let cats = try await ESPN.mlbFielding(group: nil)
            try dcExpect(cats.count >= 4, "only \(cats.count) categories")
            return "\(cats.count) categories"
        }
        add("ESPN", "NBA play-by-play + win probability") {
            guard let g = try await GameFeed.days(dcLeague("nba"), dcDaysBack(6)).last(where: { $0.state == .post }) else {
                throw DataCheckFailure(message: "no finished game")
            }
            let s = try await ESPN.summary(dcLeague("nba"), id: g.id)
            try dcExpect(s["plays"].array.count > 100, "only \(s["plays"].array.count) plays")
            try dcExpect(s["winprobability"].array.count > 20, "no win probability")
            return "\(s["plays"].array.count) plays"
        }
        add("ESPN", "NBA preview") {
            let today = Calendar.current.startOfDay(for: Date())
            let days = (1...3).map { Calendar.current.date(byAdding: .day, value: $0, to: today)! }
            guard let g = try await GameFeed.days(dcLeague("nba"), days).first(where: { $0.state == .pre }) else { return "no upcoming game" }
            let s = try await ESPN.summary(dcLeague("nba"), id: g.id)
            try dcExpect(!s["lastFiveGames"].array.isEmpty, "no recent form")
            return "predictor \(s["predictor"].exists ? "yes" : "no"), odds \(s["pickcenter"].array.isEmpty ? "no" : "yes"), injuries \(s["injuries"].array.count)"
        }
        add("Search", "National teams, players, riders and drivers") {
            let germany = await SearchIndex.search("German")
            try dcExpect(germany.contains { $0.subtitle == League.byId("wc")?.name || $0.subtitle == League.byId("unl")?.name }, "no national team")
            let ranked = try await Tennis.rankings()
            let drivers = try await F1.driverStandings()
            guard let player = ranked.first, let driver = drivers.first else { return "no rankings at the moment" }
            let players = await SearchIndex.search(player.name)
            try dcExpect(players.contains { $0.name == player.name }, "\(player.name) not found")
            let racing = await SearchIndex.search(driver.name)
            try dcExpect(racing.contains { $0.name == driver.name }, "\(driver.name) not found")
            return "\(germany.count) hits for German, found \(player.name) and \(driver.name)"
        }
        // The app's own rules, checked without the network.
        add("Logic", "Dates") {
            guard let d = ESPNDate.parse("2026-12-26T17:30Z") else { throw DataCheckFailure(message: "ESPN date not read") }
            try dcExpect(d.timeIntervalSince1970 == 1_798_306_200, "wrong time: \(d.timeIntervalSince1970)")
            try dcExpect(ESPNDate.parse("2026-12-26T17:30:00.000Z") == d, "milliseconds not read")
            try dcExpect(ESPNDate.parse("tomorrow") == nil, "nonsense accepted")
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(secondsFromGMT: 0)!
            try dcExpect(ESPNDate.ymd(d, in: utc) == "20261226", ESPNDate.ymd(d, in: utc))
            try dcExpect(Fmt.month(d) == "Dec", "month not English: \(Fmt.month(d))")
            try dcExpect(Fmt.text("20–25 January") == "20–25 Jan", Fmt.text("20–25 January"))
            try dcExpect(dcLeague("nba").awayFirst && dcLeague("mlb").awayFirst && !dcLeague("euroleague").awayFirst
                         && !dcLeague("bbl").awayFirst && !dcLeague("prem").awayFirst, "which side is listed first")
            return Fmt.dayLong(d)
        }
        add("Logic", "Refused connection") {
            try dcExpect(HTTP.isRefusal(status: 403, host: "site.api.espn.com"), "ESPN's 403 not read as a refusal")
            try dcExpect(HTTP.isRefusal(status: 403, host: "site.web.api.espn.com"), "ESPN's second address missed")
            try dcExpect(!HTTP.isRefusal(status: 403, host: "en.wikipedia.org"), "another site read as ESPN")
            try dcExpect(!HTTP.isRefusal(status: 500, host: "site.api.espn.com"), "a server error read as a refusal")
            return "only ESPN's 403 pauses requests"
        }
        add("Logic", "Table order") {
            func row(_ id: String, _ rank: Int, _ points: Int, _ scored: Int, _ against: Int) -> StandingRow {
                StandingRow(id: id, name: id, short: id, abbr: id, logo: nil,
                            stats: ["rank": "\(rank)", "points": "\(points)", "gamesPlayed": "10", "pointsFor": "\(scored)",
                                    "pointsAgainst": "\(against)", "pointDifferential": "\(scored - against)"],
                            noteColor: nil, noteText: rank == 1 ? "Champions League" : nil)
            }
            let table = [row("A", 1, 20, 15, 10), row("B", 2, 18, 20, 10), row("C", 3, 17, 12, 12)]
            var game = stubGame(id: "x", leagueId: "bl1", date: Date())
            game.home.id = "C"; game.home.score = "3"
            game.away.id = "A"; game.away.score = "0"
            // C wins 3:0 and goes past B (20 points) and A.
            let after = applyFinished(table, pending: ["C": [game], "A": [game]])
            try dcExpect(after.map(\.id) == ["C", "A", "B"], "by goal difference: \(after.map(\.id))")
            try dcExpect(after[0].noteText == "Champions League" && after[0].stats["rank"] == "1", "zone did not stay with the position")
            try dcExpect(after[0].stats["points"] == "20" && after[1].stats["gamesPlayed"] == "11", "wrong totals")
            // Level on points with head-to-head leagues: the old order stays.
            let level = applyFinished(table, pending: ["C": [game], "A": [game]], headToHead: true)
            try dcExpect(level.map(\.id) == ["A", "C", "B"], "head-to-head: \(level.map(\.id))")
            game.state = .live
            let live = applyLive(table, games: [game])
            try dcExpect(live.rows.first?.id == "C" && live.live["C"]?.movement == 2, "live table")
            try dcExpect(sortRows(dcLeague("epl"), table.reversed(), divisions: false).map(\.id) == ["A", "B", "C"], "rank order")
            return "finished, head-to-head and live"
        }
        add("Logic", "League bar and tennis") {
            let leagues = ["nba", "dfb", "epl", "bl3", "bl1"].map { dcLeague($0) }
            let bar = LeagueBar.groups(leagues, moved: false).map { $0.map(\.id) }
            try dcExpect(bar == [["bl1", "bl3", "dfb"], ["epl"], ["nba"]], "bar order \(bar)")
            let now = Date()
            func event(_ id: String, _ tier: TennisTier, _ from: Int, _ to: Int) -> TournamentSummary {
                TournamentSummary(id: id, name: id, start: now.addingTimeInterval(Double(from) * 86_400),
                                  end: now.addingTimeInterval(Double(to) * 86_400), tier: tier, venue: nil, champion: nil)
            }
            let small = event("250", .t250, -1, 3), slam = event("slam", .slam, 20, 34)
            try dcExpect(TennisHome.hero([slam, small], now: now)?.id == "250", "a running event comes first")
            try dcExpect(TennisHome.hero([event("next", .t250, 5, 9), slam], now: now)?.id == "slam", "then the next Slam")
            let swiped = LeagueSwipe.siblings(of: dcLeague("epl"), visible: leagues, moved: false).map(\.id)
            try dcExpect(swiped == ["bl1", "bl3", "dfb", "epl"], "swipe order \(swiped)")
            return "bar, swipe and tennis hero"
        }
        add("Football", "Cup between rounds") {
            let month = Calendar.current.component(.month, from: Date())
            let status = await ESPN.status(dcLeague("dfb"))
            try dcExpect(month == 6 || month == 7 || status != "Off Season", "DFB-Pokal shown as \(status ?? "nothing")")
            return status ?? "no status"
        }
        add("Logic", "Names") {
            let koeln = ClubNames.fix(name: "FC Cologne", short: "Cologne", abbr: "COL")
            try dcExpect(koeln.name == "1. FC Köln" && koeln.abbr == "KÖL", "\(koeln)")
            try dcExpect(shortForm("Hamburger SV") == "HSV" && shortForm("Hannover 96") == "Hannover 96", "club short forms")
            try dcExpect(tableName("Nottingham Forest") == "Forest", "table name")
            let munich = EuroLeague.clubName("MUN", "FC Bayern Munich", "Bayern Munich")
            try dcExpect(munich.full == "FC Bayern München" && munich.short == "Bayern München", "EuroLeague names \(munich)")
            try dcExpect(Tennis.cleanPlace("Brisbane, New Zealand") == "Brisbane, Australia"
                         && Tennis.cleanPlace("Hong Kong, Hong Kong, China") == "Hong Kong, China", "tennis places")
            let registered = CyclingPeople.tidy("Italy (1999–2016) UAE (2017–present)")
            let founded = CyclingPeople.tidy("1999 (1999)")
            try dcExpect(registered == "UAE" && founded == "1999", "team text \(registered) \(founded)")
            try dcExpect(PlayerNames.eventName("Jón Dagur Þorsteinsson") == "J. Þorsteinsson", PlayerNames.eventName("Jón Dagur Þorsteinsson"))
            try dcExpect(PlayerNames.eventName("Virgil van Dijk") == "V. van Dijk", PlayerNames.eventName("Virgil van Dijk"))
            try dcExpect(SearchIndex.matches("FC Zürich", "zurich"), "accents in search")
            return "clubs, players and search"
        }
        add("Weather", "Venues and forecast") {
            let races = try await F1.races()
            try dcExpect(races.allSatisfy { $0.latitude != nil && $0.longitude != nil }, "F1 circuit without coordinates")
            #if targetEnvironment(simulator)
            // Neither needs to work in the unsigned simulator build.
            let town = try? await VenueWeather.location(.town("Birmingham, England"))
            let found = town.map { String(format: "%.1f, %.1f", $0.coordinate.latitude, $0.coordinate.longitude) }
            return "\(races.count) circuits; town lookup \(found ?? "failed"); forecast not tested in the simulator"
            #else
            let f = try await VenueWeather.forecast(.town("Berlin, Germany"), at: Date(), maxAge: 0)
            return "\(races.count) circuits; Berlin now \(Int(f.temperature.rounded()))°, \(f.condition)"
            #endif
        }
        add("ESPN", "Team page") {
            let l = dcLeague("nba")
            guard let row = try await ESPN.standings(l, divisions: false).flatMap(\.rows).first else {
                throw DataCheckFailure(message: "no team to open")
            }
            let t = try await ESPN.team(l, id: row.id)
            try dcExpect(!t.games.isEmpty, "no schedule")
            try dcExpect(!t.roster.isEmpty, "no roster")
            return "\(t.name): \(t.games.count) games, \(t.roster.count) players"
        }
        add("ESPN", "Football team across competitions") {
            let l = dcLeague("epl")
            guard let row = try await ESPN.standings(l, divisions: false).flatMap(\.rows).first else {
                throw DataCheckFailure(message: "no team to open")
            }
            let t = try await ESPN.team(l, id: row.id)
            try dcExpect(!t.games.isEmpty, "no schedule")
            return "\(t.name): \(t.games.count) games"
        }
        add("ESPN", "Teams of a cup") {
            let teams = try await ESPN.teamList(dcLeague("dfb"))
            try dcExpect(teams.count >= 30, "only \(teams.count) teams")
            return "\(teams.count) teams"
        }
        add("ESPN", "National team across competitions") {
            let t = await ESPN.teamGames(dcLeague("unl"), id: "481")
            try dcExpect(!t.games.isEmpty, "no games for Germany")
            return "\(t.games.count) games: \(t.competitions.map(\.short).joined(separator: ", "))"
        }
        add("ESPN", "Brackets") {
            var out: [String] = []
            for id in ["nba", "mlb", "wc", "ucl", "dfb"] {
                let l = dcLeague(id)
                // NBA / MLB bracket code is tested on the last finished playoffs (off-season it shows nothing).
                let r = (try? await Brackets.load(l, season: l.family == .basketball || l.family == .baseball ? Brackets.lastFinishedSeason(l) : nil)) ?? []
                out.append("\(id): " + r.map { "\($0.name) \($0.ties.count)" }.joined(separator: ", "))
            }
            try dcExpect(out.contains { $0.hasPrefix("mlb:") && $0.contains("World Series 1") } || out.contains { $0.hasPrefix("nba:") && $0.contains("Finals 1") },
                         out.joined(separator: " · "))
            let wc = out.first { $0.hasPrefix("wc:") } ?? ""
            try dcExpect(wc.contains("Round of 32 16") && wc.contains("Round of 16 8") && wc.contains("Quarterfinals 4") && wc.contains("Semifinals 2"),
                         "World Cup rounds: " + wc)
            for id in ["ucl", "dfb"] {
                try dcExpect(out.contains { $0.hasPrefix("\(id): ") && $0.count > id.count + 3 }, "\(id) bracket empty: " + out.joined(separator: " · "))
            }
            return out.joined(separator: " · ")
        }
        add("OpenLigaDB", "3. Liga") {
            let l = dcLeague("bl3")
            let table = try await l.source.standings(l, divisions: false)
            let games = try await OpenLiga.games(l)
            try dcExpect((table.first?.rows.count ?? 0) >= 18, "table rows: \(table.first?.rows.count ?? 0)")
            return "\(table.first?.rows.count ?? 0) teams, leader \(table.first?.rows.first?.name ?? "?"), \(games.count) matches"
        }
        add("ESPN", "News") {
            let league = try await News.articles(dcLeague("bl1"))
            let team = try await News.articles(dcLeague("nba"), teamId: "8")
            try dcExpect(!league.isEmpty, "no league news")
            return "Bundesliga \(league.count) (\(league.first?.headline.prefix(40) ?? "")) · Pistons \(team.count)"
        }
        add("ESPN", "Game recaps") {
            var out: [String] = []
            for id in ["nba", "mlb"] {
                let l = dcLeague(id)
                guard let path = l.espn else { continue }
                var day = Date().addingTimeInterval(-86_400)
                for _ in 0..<6 {
                    let finished = try await ESPN.scoreboard(l, date: day).filter { $0.state == .post }.prefix(3)
                    for g in finished {
                        let s = try await HTTP.shared.json(URL(string: "\(ESPN.site)/\(path)/summary?event=\(g.id)")!, maxAge: 600)
                        let all = News.allVideos(s)
                        let recaps = News.videos(s)
                        try dcExpect(recaps.count <= max(1, all.count / 2), "\(recaps.count) of \(all.count) clips look like recaps: the filter is too wide")
                        out.append("\(id) \(g.away.abbr)@\(g.home.abbr): \(recaps.count) of \(all.count) clips are recaps" +
                                   (all.isEmpty ? "" : " [" + all.prefix(4).map { "\($0.title.prefix(70)) \($0.seconds ?? 0)s\($0.isRecap ? " RECAP" : "")" }.joined(separator: " | ") + "]"))
                    }
                    if !finished.isEmpty { break }
                    day = day.addingTimeInterval(-86_400)
                }
            }
            return out.isEmpty ? "no recent games" : out.joined(separator: " || ")
        }
        add("Push server", "Cloudflare Worker reachable") {
            guard let host = RemoteAlertBackend.shared.host, let url = URL(string: "https://\(host)/") else { return "not set up yet (PUSH_HOST is empty)" }
            let text = try await HTTP.shared.text(url, maxAge: 0)
            try dcExpect(text.contains("scoreline push ok"), "unexpected answer from \(host)")
            return "\(host) answers"
        }
        add("Formula 1", "Calendar, results, standings (Jolpica)") {
            let races = try await F1.races()
            try dcExpect(races.count >= 15, "only \(races.count) races")
            var out = "\(races.count) races"
            if let done = races.last(where: \.isFinished) {
                let sessions = try await F1.sessions(done)
                let race = sessions.first { $0.name == "Race" }
                try dcExpect(race.map { $0.rows.count >= 10 } ?? false, "\(done.name): no race result")
                out += " · \(done.name): winner \(race?.rows.first?.driver.name ?? "-"), \(sessions.map(\.name).joined(separator: "/"))"
            }
            let drivers = try await F1.driverStandings()
            let teams = try await F1.constructorStandings()
            try dcExpect(drivers.count >= 10 && teams.count >= 8, "\(drivers.count) drivers, \(teams.count) teams")
            return out + " · leader \(drivers.first?.name ?? "-") (\(drivers.first?.points ?? "-")), \(teams.first?.name ?? "-")"
        }
        add("Formula 1", "Driver and team pages") {
            let ranks = try await F1.rankings()
            guard let lead = ranks.drivers.first?.driver, let team = ranks.teams.first?.teamRef else { throw DataCheckFailure(message: "no standings") }
            try dcExpect(ranks.drivers.allSatisfy { $0.driver != nil && !($0.driver?.wiki.isEmpty ?? true) }, "driver without Wikipedia link")
            let p = try await F1.driverProfile(lead)
            if p.seasons.isEmpty { throw DataCheckFailure(message: "\(lead.name): no career seasons (\(await F1.historyDebug(lead.id)))") }
            try dcExpect(p.standing != nil, "\(lead.name): no standing")
            try dcExpect(!p.results.isEmpty, "\(lead.name): no season results")
            try dcExpect(!p.seasons.isEmpty, "\(lead.name): no career seasons")
            let t = try await F1.teamProfile(team)
            try dcExpect(t.drivers.count >= 2, "\(team.name): \(t.drivers.count) drivers")
            try dcExpect(!t.results.isEmpty && !t.seasons.isEmpty, "\(team.name): results \(t.results.count), seasons \(t.seasons.count)")
            let photo = await F1.photo(wiki: lead.wiki)
            let flags = ranks.drivers.filter { F1.flag($0.driver?.nationality ?? "").isEmpty }.map { $0.driver?.nationality ?? "?" }
            return "\(lead.name): \(p.results.count) races, \(p.seasons.count) seasons, photo \(photo == nil ? "none" : "ok") · \(team.name): \(t.drivers.count) drivers, \(t.results.count) races, \(t.seasons.count) seasons · no flag for: \(flags.isEmpty ? "-" : Set(flags).sorted().joined(separator: ", "))"
        }
        add("Formula 1", "Race pages") {
            // The last finished race: standings after it are required, the optional cards are only reported.
            let races = try await F1.races()
            guard let last = races.last(where: \.isFinished) else { return "no finished race this season yet" }
            try dcExpect(!last.circuitId.isEmpty, "\(last.name): no circuit id")
            let sessions = try await F1.sessions(last)
            let raceRows = sessions.first { $0.name == "Race" }?.rows ?? []
            try dcExpect(raceRows.count >= 10, "\(last.name): \(raceRows.count) race rows")
            let numbers = raceRows.filter { !$0.raceNumber.isEmpty }.count
            let after = await F1.standingsAfter(last)
            try dcExpect((after?.drivers.count ?? 0) >= 10, "\(last.name): no standings after the race")
            let pits = await F1.pitStops(last)
            let winners = await F1.circuitWinners(last)
            let circuit = await F1.circuitInfo(last)
            let laps = await F1.lapChart(last)
            let fastest = raceRows.first { $0.fastest }
            let lapText: String = laps.map { "\($0.lapCount) laps, \($0.positions.count) drivers" } ?? "none"
            let a: String = "\(last.name): \(raceRows.count) rows, \(numbers) car numbers, fastest lap \(fastest?.fastestLap ?? "-")"
            let b: String = "standings after: \(after?.drivers.count ?? 0) drivers, \(after?.teams.count ?? 0) teams"
            let c: String = "pit stops \(pits.count), circuit winners \(winners.count), circuit text \(circuit?.text == nil ? "none" : "ok"), lap chart \(lapText)"
            return a + " · " + b + " · " + c
        }
        add("Diagnostics", "OpenF1 tyre stints") {
            // Historical OpenF1 data for the last finished race (its live data is a paid service and is not used).
            let races = try await F1.races()
            guard let last = races.last(where: \.isFinished) else { return "no finished race" }
            guard let found = await F1.stintsDebug(last) else { return "\(last.name): OpenF1 gave no stints (hidden in the app)" }
            let rows = ((try? await F1.sessions(last))?.first { $0.name == "Race" }?.rows) ?? []
            let matched = rows.filter { found.0[$0.raceNumber] != nil }.count
            return "\(last.name): \(found.1); \(matched) of \(rows.count) classified drivers matched by car number"
        }
        add("Diagnostics", "F1 photos and logos") {
            // How many drivers have a Wikipedia photo and which teams have a resolvable logo.
            let ranks = try await F1.rankings()
            var missing: [String] = []
            for s in ranks.drivers { if let d = s.driver, await F1.photo(wiki: d.wiki) == nil { missing.append(d.short) } }
            var logos: [String] = []
            for s in ranks.teams {
                guard let t = s.teamRef else { continue }
                let found = await F1.logo(teamId: t.id, wiki: t.wiki)
                logos.append("\(t.id)=\(found == nil ? "NONE" : "ok")(\(t.wiki))")
            }
            return "\(ranks.drivers.count - missing.count) of \(ranks.drivers.count) photos, missing: \(missing.joined(separator: ", ")) || logos: \(logos.joined(separator: ", "))"
        }
        add("App", "Expiry date from a provisioning profile") {
            // A profile is a signed blob around an XML plist; build one and read it back.
            let expiry = Date(timeIntervalSince1970: 1_800_000_000)
            let profile: [String: Any] = ["Name": "test", "ExpirationDate": expiry]
            let plist = try PropertyListSerialization.data(fromPropertyList: profile, format: .xml, options: 0)
            var blob = Data([0x30, 0x82, 0x01, 0x00, 0xFF, 0x00])
            blob.append(plist)
            blob.append(Data([0x00, 0xA0, 0x81]))
            let parsed = AppExpiry.expiry(inProfile: blob)
            try dcExpect(parsed == expiry, "parsed \(String(describing: parsed))")
            try dcExpect(AppExpiry.expiry(inProfile: Data([1, 2, 3])) == nil, "garbage parsed")
            let info = AppExpiry.current()
            return "parser OK; this build: " + (info.map { "\($0.date.formatted(date: .abbreviated, time: .shortened))\($0.estimated ? " (estimated, no profile)" : "")" } ?? "none")
        }
        add("API-Football", "Key and quota") {
            guard APIFootball.hasKey else { return "no key on this device (cards hidden)" }
            return await APIFootball.quota()
        }
        add("ESPN", "Search: football club leagues") {
            let map = await ESPN.footballClubLeagues()
            let leagues = Set(map.values)
            try dcExpect(["epl", "bl1", "laliga", "seriea", "ligue1", "champ"].allSatisfy { leagues.contains($0) },
                         "only \(leagues.sorted().joined(separator: ", "))")
            return "\(map.count) clubs in \(leagues.count) leagues"
        }
        add("Notifications", "Logo picture") {
            var images: [UIImage] = []
            for id in ["13", "14"] {
                let address = "https://a.espncdn.com/i/teamlogos/nba/500/\(id == "13" ? "lal" : "mia").png"
                if let image = await NotificationArt.download(address) { images.append(image) }
            }
            try dcExpect(images.count == 2, "loaded \(images.count) of 2 logos")
            let picture = NotificationArt.picture(images)
            try dcExpect(picture.size.width == 300, "wrong size")
            return "2 logos drawn"
        }
        add("ESPN", "Tennis player season") {
            let ranks = try await Tennis.rankings()
            guard let top = ranks.first else { throw DataCheckFailure(message: "no rankings") }
            var season = try await Tennis.playerSeason(id: top.playerId, year: dcYear)
            if season.matches.isEmpty { season = try await Tennis.playerSeason(id: top.playerId, year: dcYear - 1) }
            try dcExpect(!season.matches.isEmpty, "no matches for the number one")
            return "\(season.matches.count) matches, \(season.titles.count) titles"
        }
        add("ESPN", "Postponed games") {
            let off = statusInfo(J(["type": ["state": "post", "name": "STATUS_POSTPONED", "completed": false]] as [String: Any]), family: .baseball)
            try dcExpect(off.state == .pre && off.text == "Postponed", "postponed read as \(off.state.rawValue) \(off.text)")
            let done = statusInfo(J(["type": ["state": "post", "name": "STATUS_FULL_TIME", "completed": true, "shortDetail": "FT"]] as [String: Any]), family: .soccer)
            try dcExpect(done.state == .post, "finished game read as \(done.state.rawValue)")
            return "postponed games are not results"
        }
        add("OpenLigaDB", "Score during a match") {
            // An hour ago, not marked finished: half-time 0:1, then two more goals.
            let kickoff = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3600))
            let match: [String: Any] = [
                "matchID": 1, "matchDateTimeUTC": kickoff, "matchIsFinished": false,
                "matchResults": [["resultTypeID": 1, "pointsTeam1": 0, "pointsTeam2": 1]],
                "goals": [["goalID": 3, "scoreTeam1": 2, "scoreTeam2": 1], ["goalID": 1, "scoreTeam1": 0, "scoreTeam2": 1]],
            ]
            let g = OpenLiga.game(J(match), league: dcLeague("bl3"))
            try dcExpect(g.state == .live && g.home.score == "2" && g.away.score == "1",
                         "\(g.state.rawValue) \(g.home.score ?? "-"):\(g.away.score ?? "-")")
            return "live score follows the goals, not the half-time result"
        }
        add("ESPN", "Team leaders") {
            var out: [String] = []
            for (id, team, name) in [("nba", "8", "Detroit Pistons"), ("mlb", "8", "Milwaukee Brewers"), ("bl1", "132", "Bayern München")] {
                let l = await TeamLeaders.load(dcLeague(id), teamId: team, teamName: name)
                out.append("\(id): \(l.count) (\(l.first.map { "\($0.category) \($0.name) \($0.value)" } ?? "-"))")
            }
            try dcExpect(out.allSatisfy { !$0.contains(": 0 ") }, out.joined(separator: " · "))
            return out.joined(separator: " · ")
        }
        add("ESPN", "Player page") {
            let l = dcLeague("nba")
            guard let id = try await ESPN.leaders(l).first?.leaders.first?.athleteId else {
                throw DataCheckFailure(message: "no player to open")
            }
            let p = try await ESPN.player(l, id: id)
            try dcExpect(!p.name.isEmpty, "no name")
            try dcExpect(!p.seasonStats.isEmpty || !p.tables.isEmpty, "no stats")
            return p.name
        }
        add("ESPN", "Search") {
            let hits = await ESPN.search("Arsenal")
            try dcExpect(hits.contains { $0.kind == "team" }, "no team found for 'Arsenal'")
            return "\(hits.count) results"
        }
        add("ESPN", "NBA Cup") {
            let d = try await NBACup.load(year: ESPN.nbaCupYear())
            try dcExpect(d.groups.count == 6, "\(d.groups.count) groups instead of 6")
            try dcExpect(d.groups.allSatisfy { $0.rows.count == 5 }, "a group doesn't have 5 teams")
            return "6 groups"
        }

        // MARK: easyCredit BBL
        add("BBL", "Standings") {
            let rows = try await BBL.standings().flatMap(\.rows)
            try dcExpect(rows.count >= 16, "only \(rows.count) teams")
            return "\(rows.count) teams"
        }
        add("BBL", "Games") {
            let games = try await BBL.games()
            try dcExpect(!games.isEmpty, "no games")
            return "\(games.count) games"
        }
        add("BBL", "Stat leaders") {
            let cats = try await BBL.leaders()
            try dcExpect(cats.count >= 6, "only \(cats.count) categories")
            try dcExpect(cats.allSatisfy { !$0.leaders.isEmpty }, "empty category")
            return "\(cats.count) categories, top scorer \(cats.first?.leaders.first?.name ?? "?")"
        }
        add("BBL", "Game detail") {
            guard let g = try await BBL.games().last(where: { $0.state == .post }) else { return "no finished game yet" }
            _ = try await BBL.gameDetail(g.id)
            return "\(g.home.abbr) v \(g.away.abbr)"
        }

        // MARK: Tennis
        add("Tennis", "ATP season") {
            let s = try await Tennis.season(dcYear)
            try dcExpect(s.count >= 40, "only \(s.count) tournaments")
            try dcExpect(s.contains { $0.tier == .slam }, "no Grand Slams found")
            try dcExpect(s.contains { $0.tier == .masters }, "no Masters 1000 found")
            return "\(s.count) tournaments"
        }
        add("Tennis", "Tournament draw") {
            var s = try await Tennis.season(dcYear)
            if !s.contains(where: { $0.end < Date() && $0.wikiTitle == nil }) { s = try await Tennis.season(dcYear - 1) }
            guard let t = s.last(where: { $0.end < Date() && $0.wikiTitle == nil && $0.tier == .slam })
                    ?? s.last(where: { $0.end < Date() && $0.wikiTitle == nil }) else {
                throw DataCheckFailure(message: "no finished tournament")
            }
            let ev = try await Tennis.tournament(t, grouping: "mens-singles")
            try dcExpect((ev?.matches.count ?? 0) >= 15, "draw has \(ev?.matches.count ?? 0) matches")
            return "\(t.name): \(ev?.matches.count ?? 0) matches"
        }
        add("Tennis", "Race to the Finals") {
            var r = try await ATPRace.load(year: dcYear)
            // No race yet in the first weeks of a year: test the reader on last season.
            if r.entries.isEmpty && Calendar.current.component(.month, from: Date()) == 1 { r = try await ATPRace.load(year: dcYear - 1) }
            if r.entries.isEmpty {
                // Report the tables near "Race to" so the parser can be fixed.
                guard let url = CyclingService.wikiURL("\(dcYear) ATP Tour") else { return "bad title" }
                let html = try await HTTP.shared.text(url, maxAge: 3600)
                let heads = WikiHTML.tables(in: html).filter { $0.rows.prefix(3).joined().joined().lowercased().contains("point") }
                    .prefix(6).map { "[" + $0.rows.prefix(3).map { $0.prefix(5).joined(separator: "/") }.joined(separator: " | ") + "]" }
                throw DataCheckFailure(message: "no race table (\(html.lowercased().contains("race to") ? "has" : "no") 'race to'); tables: " + heads.joined(separator: " "))
            }
            return "\(r.title): \(r.entries.count) players, leader \(r.entries[0].name) \(r.entries[0].points), \(r.entries.filter(\.qualified).count) marked Q"
        }
        add("Tennis", "Rankings") {
            let r = try await Tennis.rankings()
            let needed = r.first?.season == nil ? 50 : 10
            try dcExpect(r.count >= needed, "only \(r.count) players")
            try dcExpect(r.prefix(20).filter { $0.flag != nil }.count >= 15, "flags missing")
            try dcExpect(r.prefix(20).filter { $0.headshot != nil }.count >= 10, "photos missing")
            let season = r.first?.season.map { " (end of " + String($0) + ", Wikipedia)" } ?? ""
            let known = r.prefix(20).filter { !$0.playerId.hasPrefix("wiki-") }.count
            return "\(r.count) players\(season), leader \(r.first?.name ?? "-") \(Int(r.first?.points ?? 0)), \(known) of the top 20 with a player page"
        }
        add("Diagnostics", "Tennis headshots") {
            // Top 100: how many photos each source delivers (ESPN, then ATP Tour, then SofaScore).
            let r = try await Tennis.rankings().prefix(100)
            var espn = 0, atp = 0, sofa = 0, none: [String] = []
            for p in r {
                if let h = p.headshot, await ImageStore.shared.image(h) != nil { espn += 1; continue }
                if await TennisPhotos.atpHeadshot(p.name) != nil { atp += 1; continue }
                if await TennisPhotos.sofascoreHeadshot(p.name) != nil { sofa += 1; continue }
                none.append(p.name)
            }
            return "\(espn + atp + sofa) of \(r.count) have photos: ESPN \(espn), ATP Tour \(atp), SofaScore \(sofa)"
                + (none.isEmpty ? "" : " || none: " + none.prefix(30).joined(separator: ", "))
        }
        add("Tennis", "Laver Cup") {
            let y = Calendar.current.component(.month, from: Date()) >= 10 ? dcYear : dcYear - 1
            let d = try await LaverCup.load(year: y, finished: true)
            try dcExpect(!d.matches.isEmpty, "no matches")
            return "\(y): Europe \(d.europe) – World \(d.world)"
        }
        add("Tennis", "Davis Cup") {
            let y = dcYear - 1   // last finished Finals
            let ties = try await DavisCup.load("\(y) Davis Cup Finals", finished: true)
            try dcExpect(!ties.isEmpty, "no ties")
            let withRubbers = ties.filter { !$0.parsed.isEmpty }
            let names = ties.prefix(3).map { "\($0.teamA) \($0.score.a)-\($0.score.b) \($0.teamB) [\($0.parsed.count) rubbers]" }
            if withRubbers.isEmpty {
                // Show what follows the first tie header, to fix the rubber parser.
                let html = try await WikiEvents.page("\(y) Davis Cup Finals", finished: true)
                let samples = WikiHTML.tables(in: html).filter { t in t.rows.count >= 3 && t.rows.joined().joined().contains("–") }.prefix(3)
                    .map { "[" + $0.rows.prefix(4).map { $0.joined(separator: "/") }.joined(separator: " | ") + "]" }
                throw DataCheckFailure(message: "no rubbers: " + names.joined(separator: "; ") + " || tables: " + samples.joined(separator: " "))
            }
            return "\(y): \(ties.count) ties, \(withRubbers.count) with rubbers · " + names.joined(separator: "; ")
        }

        // MARK: Cycling (Wikipedia)
        add("Cycling", "Grand Tours") {
            var out: [String] = []
            for def in TourDef.all {
                let y = CyclingService.isFinished(def, dcYear) ? dcYear : dcYear - 1
                let e = try await CyclingService.load(def, year: y)
                try dcExpect(e.stages.count >= 18, "\(def.short) \(y): \(e.stages.count) stages")
                try dcExpect(!(e.classifications[.gc] ?? []).isEmpty, "\(def.short) \(y): no GC")
                out.append("\(def.short) \(e.stages.count)")
            }
            return out.joined(separator: ", ")
        }
        add("Cycling", "WorldTour calendar") {
            let races = try await WorldTour.calendar(dcYear)
            try dcExpect(races.count >= 25, "only \(races.count) races")
            return "\(races.count) races"
        }
        add("Cycling", "One-day race") {
            var races = try await WorldTour.calendar(dcYear)
            let finished = { (r: WTRace) -> Bool in r.start != nil && r.start == r.end && (r.end ?? .distantFuture) < Date() }
            if !races.contains(where: finished) { races = try await WorldTour.calendar(dcYear - 1) }
            guard let r = races.last(where: finished) else {
                throw DataCheckFailure(message: "no finished one-day race")
            }
            let res = try await WorldTour.oneDay(r)
            try dcExpect(res.results.count >= 5, "\(r.name): \(res.results.count) results")
            return "\(r.name): winner \(res.results.first?.name ?? "?")"
        }
        add("Cycling", "Rider page") {
            let p = try await CyclingPeople.rider("Tadej Pogačar")
            try dcExpect(!p.teams.isEmpty, "no team history")
            try dcExpect(!p.majorWins.isEmpty, "no major wins")
            let t = CyclingTrophies(p.majorWins)
            let wins: String = p.majorWins.map { "\($0.category): " + $0.items.prefix(8).joined(separator: "; ") }.joined(separator: " | ")
            try dcExpect((t.tours["tour"] ?? 0) >= 4 && t.worlds >= 1 && t.monumentTotal >= 5, "trophies not read from: \(wins)")
            let mon: String = t.monuments.map { "\($0.name) \($0.count)" }.joined(separator: ", ")
            return "\(p.teams.count) teams, \(p.majorWins.count) win categories, Tour \(t.tours["tour"] ?? 0), Giro \(t.tours["giro"] ?? 0), Worlds \(t.worlds), Grand Tour stages \(t.stageWins), \(mon)"
        }
        add("Cycling", "Latest race podium") {
            let hub = try await CyclingHub.load()
            guard let latest = hub.latest else { throw DataCheckFailure(message: "no finished race") }
            let places = try await CyclingHub.podium(latest)
            try dcExpect(places.count == 3, "\(latest.name): \(places.count) places")
            let names: String = places.map { "\($0.place). \($0.name) \($0.value)" }.joined(separator: ", ")
            return "\(latest.name): \(names); upcoming \(hub.upcoming.count)"
        }
        add("Cycling", "Team page") {
            let p = try await CyclingPeople.rider("Tadej Pogačar")
            guard let team = p.currentTeam else { throw DataCheckFailure(message: "rider has no current team") }
            let t = try await CyclingPeople.team(team)
            guard let roster = t.roster else { throw DataCheckFailure(message: "\(team): no roster") }
            let riders = RosterCard.riders(roster)
            let born = riders.filter { $0.born != nil }.count
            let sample: String = roster.rows.prefix(2).map { $0.joined(separator: "/") }.joined(separator: " | ")
            try dcExpect(riders.count >= 20 && born >= 20, "\(team): \(riders.count) riders, \(born) birthdays from: \(sample)")
            return "\(team): \(riders.count) riders, \(born) birthdays, wins from \(t.winsYear.map { String($0) } ?? "-")"
        }

        // MARK: Diagnostics (always pass; the detail shows what the sources contain)
        add("Diagnostics", "Standings names") {
            // iPhone 13: the team column is ~98 pt wide. Names use 14 pt, then 12.5 pt, then a short form.
            let big = UIFont.systemFont(ofSize: 14, weight: .semibold)
            let small = UIFont.systemFont(ofSize: 12.5, weight: .semibold)
            let column: CGFloat = 98
            var smaller: [String] = []
            var shortened: [String] = []
            for id in ["epl", "bl1", "bl2", "ucl", "uel", "uecl", "prem"] {
                guard let league = League.byId(id) else { continue }
                let groups = (try? await ESPN.standings(league, divisions: false)) ?? []
                for row in groups.flatMap(\.rows) {
                    let name = tableName(row.short)
                    func w(_ f: UIFont) -> CGFloat { (name as NSString).size(withAttributes: [.font: f]).width }
                    if w(small) > column { shortened.append("\(name) → \(shortForm(name))") }
                    else if w(big) > column { smaller.append(name) }
                }
            }
            return "\(shortened.count) shortened, \(smaller.count) in smaller text" +
                (shortened.isEmpty ? "" : " || shortened: " + Set(shortened).sorted().joined(separator: ", ")) +
                (smaller.isEmpty ? "" : " || smaller: " + Set(smaller).sorted().joined(separator: ", "))
        }
        add("Scores", "Team names fit the score rows") {
            // iPhone 13: team column 78 pt; names use 14 pt, then 12 pt, then shrink to 50% (7 pt).
            let big = UIFont.systemFont(ofSize: 14, weight: .semibold)
            let small = UIFont.systemFont(ofSize: 12, weight: .semibold)
            let column: CGFloat = 78
            var shrunk: [String] = []
            var cut: [String] = []
            var checked = Set<String>()
            for id in ["nba", "mlb", "epl", "bl1", "bl2", "seriea", "laliga", "ligue1", "ucl", "prem", "wc", "euro"] {
                let l = dcLeague(id)
                var games: [Game] = []
                for day in dcDaysBack(2) { games += (try? await ESPN.scoreboard(l, date: day)) ?? [] }
                let standings = ((try? await ESPN.standings(l, divisions: false)) ?? []).flatMap(\.rows).map(\.short)
                for name in games.flatMap({ [$0.home.short, $0.away.short] }) + standings {
                    let n = tableName(name)
                    guard checked.insert(n).inserted else { continue }
                    func w(_ f: UIFont) -> CGFloat { (n as NSString).size(withAttributes: [.font: f]).width }
                    if w(big) <= column || w(small) <= column { continue }
                    let short = shortForm(n)
                    let sw = (short as NSString).size(withAttributes: [.font: small]).width
                    if sw * 0.5 > column { cut.append(n) } else { shrunk.append(sw <= column ? "\(n) → \(short)" : "\(n) (shrinks)") }
                }
            }
            try dcExpect(cut.isEmpty, "would still be cut: " + cut.joined(separator: ", "))
            return "\(checked.count) names, \(shrunk.count) need a short form or shrinking" + (shrunk.isEmpty ? "" : ": " + shrunk.sorted().joined(separator: ", "))
        }
        add("Diagnostics", "Cup round calendars") {
            var out: [String] = []
            for id in ["wc", "ucl", "dfb"] {
                let l = dcLeague(id)
                let rounds = (try? await ESPN.cupRounds(l)) ?? []
                out.append("\(id): " + rounds.map { r in "\(r.label) [\(r.detail)] \(Fmt.dayOnly(r.start))→\(Fmt.dayOnly(r.end))" }.joined(separator: " | "))
                for r in rounds where r.start <= Date().addingTimeInterval(86_400 * 120) {
                    let games = (try? await ESPN.cupGames(l, round: r)) ?? []
                    let notes = Dictionary(grouping: games, by: { $0.note ?? "-" }).map { "\($0.key)×\($0.value.count)" }.sorted()
                    out.append("  \(id) \(r.label): \(games.count) games, \(games.filter { $0.home.id.isEmpty || $0.away.id.isEmpty }.count) w/o teams, notes \(notes.prefix(6))")
                }
            }
            return out.joined(separator: " || ")
        }
        add("Rugby", "Season stats") {
            let league = dcLeague("prem")
            let cats = try await RugbyStats.leaders(league)
            try dcExpect(!cats.isEmpty, "no stats counted")
            let tries = cats.first { $0.name == "tries" }?.leaders.first
            let pts = cats.first { $0.name == "points" }?.leaders.first
            return "top tries \(tries?.name ?? "?") \(tries?.value ?? ""), top points \(pts?.name ?? "?") \(pts?.value ?? "")"
        }
        add("Diagnostics", "Rugby squads") {
            let names = try await ESPN.standings(dcLeague("prem"), divisions: false).flatMap(\.rows).map(\.name)
            var out: [String] = []
            for n in names {
                let squad = await RugbySquad.load(teamName: n)
                if squad.isEmpty {
                    let why = await RugbySquad.diagnose(teamName: n)
                    out.append("\(n): EMPTY -> \(why)")
                }
                else { out.append("\(n): \(squad.count)") }
            }
            return out.joined(separator: " || ")
        }
        add("Diagnostics", "Tennis logos") {
            let season = try await Tennis.season(dcYear)
            var missing: [String] = []
            var found = 0
            for t in season where t.tier != .team {
                let logo = await TournamentLogos.logo(t)
                if logo != nil { found += 1 } else { missing.append(t.name) }
            }
            var traces: [String] = []
            for t in season where t.tier != .team && missing.contains(t.name) {
                guard traces.count < 3 else { break }
                let title = TournamentLogos.articleTitle(t)
                traces.append("\(t.name): " + (await WikiLogo.eventLogoTrace(english: title, germanQueries: TournamentLogos.germanQueries(t))))
            }
            return "\(found) of \(found + missing.count) have logos || " + traces.joined(separator: " || ") + " || missing: " + missing.joined(separator: ", ")
        }
        add("Diagnostics", "Race logos") {
            let races = try await WorldTour.calendar(dcYear)
            var missing: [String] = []
            for r in races {
                let logo = await RaceLogos.logo(r)
                if logo == nil { missing.append(r.name) }
            }
            var traces: [String] = []
            for name in missing.prefix(3) {
                traces.append("\(name): " + (await WikiLogo.eventLogoTrace(english: name, germanQueries: RaceLogos.germanQueries(name))))
            }
            return "\(races.count - missing.count) of \(races.count) have logos || " + traces.joined(separator: " || ") + " || missing: " + missing.joined(separator: ", ")
        }
        add("Diagnostics", "Bracket tabs") {
            // Which leagues show a Bracket tab today (only once the knockouts / playoffs have teams).
            var on: [String] = [], off: [String] = []
            for l in League.all where Brackets.has(l) {
                if await Brackets.isVisible(l) { on.append(l.id) } else { off.append(l.id) }
            }
            return "shown: \(on.joined(separator: ", ")) || hidden: \(off.joined(separator: ", "))"
        }
        add("Diagnostics", "Cycling logo files") {
            // Every image the English Wikipedia article of a team lists (local fair-use logos are not on Commons).
            let teams: [(String, [String])] = [
                ("Picnic", ["Team Picnic PostNL", "Picnic PostNL", "Picnic PostNL (men's team)", "Team Picnic PostNL (men's team)"]),
                ("Jayco", ["Team Jayco–AlUla", "Team Jayco–AlUla (men's team)", "Jayco AlUla"]),
                ("Astana", ["XDS Astana Team", "Astana Qazaqstan Team", "Astana Team"]),
                ("Arkéa", ["Arkéa–B&B Hotels", "Arkéa–B&B Hotels (men's team)", "Arkéa–Samsic"]),
            ]
            var out: [String] = []
            for (label, titles) in teams {
                var lines: [String] = []
                for t in titles {
                    guard let enc = t.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
                          let url = URL(string: "https://en.wikipedia.org/w/api.php?action=query&titles=\(enc)&prop=images&imlimit=40&redirects=1&format=json") else { continue }
                    do {
                        let j = try await HTTP.shared.json(url, maxAge: 3600)
                        guard let page = j["query"]["pages"].dict.values.first else { lines.append("'\(t)': no page"); continue }
                        let files = page["images"].array.map { $0["title"].str.replacingOccurrences(of: "File:", with: "") }
                        lines.append("'\(page["title"].str)': " + (files.isEmpty ? "no images" : files.joined(separator: " | ")))
                    } catch { lines.append("'\(t)': \(error)") }
                }
                out.append("\(label) -> " + lines.joined(separator: "; "))
            }
            return out.joined(separator: " || ")
        }
        add("News", "Web feeds") {
            // Tennis, cycling, 3. Liga and BBL news (RSS). BBL may be empty: its feed is filtered by club names.
            var parts: [String] = []
            for id in ["atp", "cycling", "bl3", "bbl"] {
                let l = dcLeague(id)
                let list = await News.leagueNews(l, limit: 15)
                let withImage = list.filter { $0.image != nil }.count
                let sources = Set(list.map { $0.source.isEmpty ? "ESPN" : $0.source }).sorted().joined(separator: "+")
                parts.append("\(id): \(list.count) items (\(sources)), \(withImage) pictures, first '\(list.first?.headline.prefix(60) ?? "-")'")
                if ["atp", "cycling", "bl3"].contains(id) { try dcExpect(!list.isEmpty, "\(id) has no news: " + parts.joined(separator: " · ")) }
            }
            return parts.joined(separator: " · ")
        }
        add("Diagnostics", "Cycling teams") {
            let tour = TourDef.all[1]
            let y = CyclingService.isFinished(tour, dcYear) ? dcYear : dcYear - 1
            let e = try await CyclingService.load(tour, year: y)
            var out: [String] = []
            var names = ((try? await CyclingTeams.worldTeams()) ?? []).map(\.name)
            if names.isEmpty { names = e.teams.prefix(24).map(\.name) }
            if !names.contains(where: { $0.contains("Movistar") }) { names.append("Movistar Team") }
            var bad = 0
            for n in names {
                let (title, s) = await CyclingPeople.teamArticle(n)
                let p = try? await CyclingPeople.team(n)
                let ok = s != nil && p?.image != nil && p?.roster != nil && p?.wins != nil
                if !ok { bad += 1 }
                let count: Int = p?.roster.map { RosterCard.riders($0).count } ?? 0
                let squad: String = "riders=\(count) winsYear=\(p?.winsYear ?? 0)"
                out.append("\(ok ? "OK" : "MISSING") \(n) -> '\(title)' \(squad) logo=\(p?.image?.absoluteString.removingPercentEncoding?.components(separatedBy: "/").last ?? "-") roster=\(p?.roster != nil) wins=\(p?.wins != nil)" + (ok ? "" : " [\(p?.trace ?? "")]"))
            }
            out.insert("\(names.count - bad) of \(names.count) complete", at: 0)
            return out.joined(separator: " || ")
        }

        add("Cycling", "UCI World Tour ranking") {
            for y in [dcYear, dcYear - 1] {
                let r = try await CyclingRankings.rankings(y)
                if !r.riders.isEmpty { return "\(y): \(r.riders.count) riders (\(r.riders.first?.name ?? "?")), \(r.teams.count) teams" }
            }
            // Report what the article has, to fix the parser.
            var report: [String] = []
            for title in CyclingRankings.articles(dcYear) {
                guard let url = CyclingService.wikiURL(title) else { continue }
                do {
                    let html = try await HTTP.shared.text(url, maxAge: 3600)
                    let heads = WikiHTML.tables(in: html).prefix(12).map { "[" + ($0.rows.first ?? []).prefix(6).joined(separator: "/") + "] \($0.rows.count) rows, 2nd: " + ($0.rows.dropFirst().first ?? []).prefix(6).joined(separator: "/") }
                    report.append("\(title): " + heads.joined(separator: " "))
                } catch { report.append("\(title): \(error)") }
            }
            throw DataCheckFailure(message: "no ranking table || " + report.joined(separator: " || "))
        }
        add("Cycling", "Team lists") {
            let wt = try await CyclingTeams.worldTeams()
            let pro = (try? await CyclingTeams.proTeams()) ?? []
            try dcExpect(wt.count >= 15, "only \(wt.count) WorldTeams: \(wt.prefix(5).map(\.name))")
            return "\(wt.count) WorldTeams (\(wt.first?.name ?? "?")), \(pro.count) ProTeams"
        }
        add("Cycling", "Win leaders") {
            var list = try await CyclingRankings.winLeaders(dcYear)
            if list.isEmpty && Calendar.current.component(.month, from: Date()) == 1 { list = try await CyclingRankings.winLeaders(dcYear - 1) }
            try dcExpect(!list.isEmpty, "no wins counted")
            return "\(list.first?.name ?? "?") \(list.first?.wins ?? 0) wins"
        }

        // MARK: Photos and logos
        add("Images", "Competition logos") {
            let urls: [URL?] = [League.byId("euroleague")?.logo, LogoAssets.nbaCup, LogoAssets.atp, LogoAssets.uciWorldTour,
                                LogoAssets.australianOpen, LogoAssets.rolandGarros, LogoAssets.wimbledon, LogoAssets.usOpen,
                                LogoAssets.giro, LogoAssets.tour, LogoAssets.vuelta]
            var broken: [String] = []
            for case let u? in urls {
                if await ImageStore.shared.image(u) == nil { broken.append(u.lastPathComponent) }
            }
            try dcExpect(broken.isEmpty, "not loading: " + broken.joined(separator: ", "))
            return "\(urls.count) logos"
        }
        return checks
    }

    /// Runs all checks, four at a time.
    static func runAll(progress: @escaping @MainActor (DataCheckResult) -> Void = { _ in }) async -> [DataCheckResult] {
        let checks = all
        var results: [DataCheckResult] = []
        await withTaskGroup(of: DataCheckResult.self) { group in
            var next = 0
            while next < min(4, checks.count) {
                let c = checks[next]
                group.addTask { await dcRun(c) }
                next += 1
            }
            for await r in group {
                results.append(r)
                await progress(r)
                if next < checks.count {
                    let c = checks[next]
                    group.addTask { await dcRun(c) }
                    next += 1
                }
            }
        }
        let order = Dictionary(uniqueKeysWithValues: checks.enumerated().map { ($1.group + "/" + $1.name, $0) })
        return results.sorted { (order[$0.id] ?? 0) < (order[$1.id] ?? 0) }
    }

    /// CI entry point: run, write the results to Documents/data-checks.json, quit.
    @MainActor static func runForCI() async {
        let results = await runAll()
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? enc.encode(results).write(to: docs.appendingPathComponent("data-checks.json"), options: .atomic)
        exit(0)
    }
}

// File-level helpers (names inside the check closures resolve more reliably than enum members).

/// Throws with `message` unless `condition` holds.
func dcExpect(_ condition: Bool, _ message: @autoclosure () -> String) throws {
    if !condition { throw DataCheckFailure(message: message()) }
}

func dcLeague(_ id: String) -> League { League.byId(id)! }

var dcYear: Int { Calendar.current.component(.year, from: Date()) }

func dcDaysBack(_ n: Int) -> [Date] {
    let today = Calendar.current.startOfDay(for: Date())
    return (0...n).map { Calendar.current.date(byAdding: .day, value: -$0, to: today)! }
}

func dcRun(_ c: DataChecks.Check) async -> DataCheckResult {
    let t0 = Date()
    do {
        let detail = try await c.run()
        return DataCheckResult(group: c.group, name: c.name, ok: true, detail: detail, seconds: Date().timeIntervalSince(t0))
    } catch {
        return DataCheckResult(group: c.group, name: c.name, ok: false, detail: error.localizedDescription, seconds: Date().timeIntervalSince(t0))
    }
}
