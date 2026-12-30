import Foundation

/// Basketball Champions League. Scores from API-Basketball (api-sports.io) with the user's own key, the
/// same one as API-Football; group tables from Wikipedia. The free plan only hands out the days from
/// yesterday to tomorrow (UTC) and 100 requests a day, so that is all that is asked for.
enum BCL {
    static let base = "https://v1.basketball.api-sports.io"
    static let leagueId = 202

    /// Key from Settings, else from the build (the same places as `APIFootball.key`; the watch has neither).
    static var key: String? {
        let typed = UserDefaults.standard.string(forKey: "apiFootballKey")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !typed.isEmpty { return typed }
        let built = (Bundle.main.object(forInfoDictionaryKey: "APIFootballKey") as? String ?? "").trimmingCharacters(in: .whitespaces)
        return built.isEmpty || built.hasPrefix("$(") ? nil : built
    }

    struct APIError: LocalizedError { let message: String; var errorDescription: String? { message } }

    private static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? .current
        return c
    }()

    static func dayString(_ date: Date) -> String {
        let c = utc.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Set while a game of today is on or about to start: today is then read again after 5 minutes.
    private static let onNow = LockedCache<String, Bool>()

    private static func day(_ offset: Int, key: String, now: Date) async throws -> [Game] {
        let date = now.addingTimeInterval(Double(offset) * 86_400)
        let name = dayString(date)
        guard let url = URL(string: "\(base)/games?date=\(name)") else { return [] }
        let age: TimeInterval = offset == 0 ? (onNow[name] == true ? 300 : 1800) : 6 * 3600
        // Yesterday's copy from while its games ran won't do.
        let floor: Date? = offset < 0 ? utc.startOfDay(for: now).addingTimeInterval(2 * 3600) : nil
        let d = try await HTTP.shared.json(url, maxAge: age, headers: ["x-apisports-key": key], notBefore: floor)
        // Errors come back as HTTP 200 with an "errors" object; don't keep those.
        let errors = d["errors"]
        if let message = errors.array.map(\.str).first ?? errors.dict.values.first?.str, !message.isEmpty {
            await HTTP.shared.invalidate(url)
            throw APIError(message: message)
        }
        let games = parse(d["response"])
        if offset == 0 {
            onNow[name] = games.contains { $0.state != .post && $0.date < now.addingTimeInterval(900) && $0.date > now.addingTimeInterval(-3 * 3600) }
        }
        return games
    }

    /// Yesterday's, today's and tomorrow's games; nothing without a key.
    static func games(now: Date = Date()) async throws -> [Game] {
        guard let key else { return [] }
        var all: [Game] = []
        var failure: Error?
        var answered = 0
        for offset in [-1, 0, 1] {
            do {
                all += try await day(offset, key: key, now: now)
                answered += 1
            } catch {
                failure = error
            }
        }
        if answered == 0, let failure { throw failure }
        var seen = Set<String>()
        return all.filter { seen.insert($0.id).inserted }.sorted { $0.date < $1.date }
    }

    /// The Champions League games in an answer that lists every league's.
    static func parse(_ response: J) -> [Game] {
        response.array.compactMap { g -> Game? in
            guard g["league"]["id"].int == leagueId, let id = g["id"].int, let ts = g["timestamp"].double else { return nil }
            let code = g["status"]["short"].str
            let state: GameState
            switch code {
            case "FT", "AOT", "AWD": state = .post
            case "Q1", "Q2", "Q3", "Q4", "OT", "BT", "HT": state = .live
            default: state = .pre
            }
            func side(_ which: String, home: Bool) -> Side {
                let t = g["teams"][which], s = g["scores"][which]
                let name = t["name"].str
                var periods = ["quarter_1", "quarter_2", "quarter_3", "quarter_4"].compactMap { s[$0].int }.map(String.init)
                if let extra = s["over_time"].int { periods.append(String(extra)) }
                return Side(id: String(t["id"].int ?? 0), name: name, short: name,
                            abbr: String(name.prefix(3)).uppercased(), logo: t["logo"].url,
                            color: nil, altColor: nil,
                            score: state == .pre ? nil : s["total"].int.map(String.init),
                            winner: nil, record: nil, linescores: state == .pre ? [] : periods, isHome: home)
            }
            var home = side("home", home: true)
            var away = side("away", home: false)
            var status = ""
            switch state {
            case .post:
                status = code == "AOT" ? "Final/OT" : "Final"
                let h = Int(home.score ?? "") ?? 0, a = Int(away.score ?? "") ?? 0
                home.winner = h > a
                away.winner = a > h
            case .live:
                let label = code == "HT" ? "Half-time" : code == "BT" ? "Break" : code
                let timer = g["status"]["timer"].string ?? g["status"]["timer"].int.map(String.init) ?? ""
                status = [label, timer.isEmpty ? "" : "\(timer)'"].filter { !$0.isEmpty }.joined(separator: " · ")
            case .pre:
                status = code == "POST" ? "Postponed" : code == "CANC" ? "Canceled" : ""
            }
            let note = [g["stage"].string, g["week"].string, g["venue"].string].compactMap { $0 }.joined(separator: " · ")
            return Game(id: String(id), leagueId: "bcl", date: Date(timeIntervalSince1970: ts),
                        state: state, statusText: status, home: home, away: away,
                        note: note.isEmpty ? nil : note, broadcast: nil, scorers: [])
        }
    }

    // MARK: Group tables (Wikipedia)

    /// "2026–27 Basketball Champions League" for the season that starts in the autumn of 2026.
    static func article(now: Date = Date()) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: now)
        let year = (c.month ?? 1) >= 9 ? (c.year ?? 2026) : (c.year ?? 2027) - 1
        return "\(year)–\(String(format: "%02d", (year + 1) % 100)) Basketball Champions League"
    }

    static func standings() async throws -> [StandingGroup] {
        #if os(watchOS)
        return []
        #else
        let html = try await WikiEvents.page(article(), finished: false)
        return await Task.detached(priority: .userInitiated) { groups(in: html) }.value
        #endif
    }

    #if !os(watchOS)
    /// Every "Group X" table of the article; the second group stage (I–L) first once it is being played.
    static func groups(in html: String) -> [StandingGroup] {
        var found: [(name: String, rows: [StandingRow])] = []
        for chunk in WikiHTML.chunks(in: html, deep: true) where chunk.title.hasPrefix("Group ") {
            for table in WikiHTML.tables(in: chunk.html) {
                let rows = rows(table)
                if rows.count >= 3 && !found.contains(where: { $0.name == chunk.title }) {
                    found.append((chunk.title, rows))
                }
            }
        }
        func second(_ g: (name: String, rows: [StandingRow])) -> Bool {
            g.name >= "Group I" && g.rows.contains { ($0.stats["gamesPlayed"] ?? "0") != "0" }
        }
        let ordered = found.filter(second) + found.filter { !second($0) }
        return ordered.map { StandingGroup(name: $0.name, rows: $0.rows) }
    }

    private static func rows(_ table: WikiTable) -> [StandingRow] {
        guard let header = table.rows.first?.map({ $0.trimmingCharacters(in: .whitespaces).lowercased() }),
              let team = header.firstIndex(where: { $0.hasPrefix("team") }),
              let played = header.firstIndex(of: "pld"),
              let won = header.firstIndex(of: "w"),
              let lost = header.firstIndex(of: "l") else { return [] }
        let pf = header.firstIndex(of: "pf"), pa = header.firstIndex(of: "pa"), pd = header.firstIndex(of: "pd")
        return table.rows.dropFirst().compactMap { cells -> StandingRow? in
            func cell(_ i: Int?) -> String {
                guard let i, i < cells.count else { return "" }
                return cells[i].trimmingCharacters(in: .whitespaces)
            }
            // "Unicaja (A)" -> "Unicaja".
            let name = cell(team).replacingOccurrences(of: #"\s*\([A-Za-z, ]{1,6}\)$"#, with: "", options: .regularExpression)
            guard !name.isEmpty, let games = Int(cell(played)), let w = Int(cell(won)) else { return nil }
            var pct = String(format: "%.3f", games > 0 ? Double(w) / Double(games) : 0)
            if pct.hasPrefix("0") { pct.removeFirst() }
            let rank = header.firstIndex(of: "pos").map { cell($0) } ?? ""
            var stats = ["gamesPlayed": String(games), "wins": String(w), "losses": cell(lost), "winPercent": pct,
                         "pointsFor": cell(pf), "pointsAgainst": cell(pa), "differential": cell(pd).replacingOccurrences(of: "−", with: "-")]
            if !rank.isEmpty {
                stats["rank"] = rank
                stats["playoffSeed"] = rank
            }
            return StandingRow(id: name, name: name, short: name, abbr: String(name.prefix(3)).uppercased(),
                               logo: nil, stats: stats, noteColor: nil, noteText: nil)
        }
    }
    #endif
}
