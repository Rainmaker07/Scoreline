import Foundation

/// API-Football (api-sports.io): xG, match stats, player ratings, events and head-to-head
/// for football, filling the cards FotMob used to fill. Needs the user's own key (free
/// plan: 100 requests a day), so everything is cached hard: finished matches for good.
enum APIFootball {
    static let base = "https://v3.football.api-sports.io"
    private static let keyDefault = "apiFootballKey"

    /// Key from Settings, else from the build (Local.xcconfig -> Info.plist).
    static var key: String? {
        let typed = UserDefaults.standard.string(forKey: keyDefault)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !typed.isEmpty { return typed }
        let built = (Bundle.main.object(forInfoDictionaryKey: "APIFootballKey") as? String ?? "").trimmingCharacters(in: .whitespaces)
        return built.isEmpty || built.hasPrefix("$(") ? nil : built
    }

    static func setKey(_ k: String) { UserDefaults.standard.set(k, forKey: keyDefault) }
    static var hasKey: Bool { key != nil }

    /// ESPN league -> API-Football league id.
    static let leagueIds: [String: Int] = [
        "bl1": 78, "bl2": 79, "bl3": 80, "dfb": 81, "epl": 39, "champ": 40, "fac": 45,
        "seriea": 135, "laliga": 140, "ligue1": 61, "ucl": 2, "uel": 3, "uecl": 848,
        "wc": 1, "euro": 4, "unl": 5, "friendly": 10,
    ]

    struct APIError: LocalizedError { let message: String; var errorDescription: String? { message } }

    private static func get(_ path: String, maxAge: TimeInterval, notBefore: Date? = nil) async throws -> J {
        guard let key, let url = URL(string: "\(base)/\(path)") else { throw APIError(message: "No API-Football key") }
        let d = try await HTTP.shared.json(url, maxAge: maxAge, headers: ["x-apisports-key": key], notBefore: notBefore)
        // Errors come back as HTTP 200 with an "errors" object; don't keep those.
        let errors = d["errors"]
        let message = errors.array.map(\.str).first ?? errors.dict.values.first?.str
        if let message, !message.isEmpty {
            await HTTP.shared.invalidate(url)
            throw APIError(message: message)
        }
        return d["response"]
    }

    // MARK: Fixture lookup

    private static let fixtureCache = LockedCache<String, Int>()

    static func season(for game: Game, leagueId: String) -> Int {
        let c = Calendar.current.dateComponents([.year, .month], from: game.date)
        if ["wc", "euro", "friendly"].contains(leagueId) { return c.year ?? 2026 }
        return (c.month ?? 1) >= 7 ? (c.year ?? 2026) : (c.year ?? 2026) - 1
    }

    static func fixtureId(for game: Game) async throws -> Int? {
        if let hit = fixtureCache[game.id] { return hit }
        guard let lid = leagueIds[game.leagueId] else { return nil }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "UTC")
        let day = f.string(from: game.date)
        let list = try await get("fixtures?league=\(lid)&season=\(season(for: game, leagueId: game.leagueId))&date=\(day)",
                                 maxAge: game.state == .pre ? 3600 * 6 : 86_400)
        for fx in list.array {
            let h = fx["teams"]["home"]["name"].str, a = fx["teams"]["away"]["name"].str
            if FotMobMatch.sameTeam(h, game.home.name) && FotMobMatch.sameTeam(a, game.away.name)
                || FotMobMatch.sameTeam(h, game.home.short) && FotMobMatch.sameTeam(a, game.away.short),
               let id = fx["fixture"]["id"].int {
                fixtureCache[game.id] = id
                return id
            }
        }
        // One side matches and the kickoff agrees.
        for fx in list.array {
            let h = fx["teams"]["home"]["name"].str, a = fx["teams"]["away"]["name"].str
            if FotMobMatch.sameTeam(h, game.home.name) || FotMobMatch.sameTeam(a, game.away.name),
               let ts = fx["fixture"]["timestamp"].double, abs(ts - game.date.timeIntervalSince1970) < 600,
               let id = fx["fixture"]["id"].int {
                fixtureCache[game.id] = id
                return id
            }
        }
        return nil
    }

    // MARK: Match data (as FotMobMatch.Data, so the existing cards show it)

    private static let dataCache = LockedCache<String, (Date, GameState, FotMobMatch.Data)>()

    static func load(_ game: Game) async -> FotMobMatch.Data? {
        guard hasKey, leagueIds[game.leagueId] != nil else { return nil }
        // Three requests each time: a live match every 10 minutes leaves room in the 100 a day.
        let ttl: TimeInterval = game.state == .live ? 600 : game.state == .post ? 86_400 * 365 : 3600
        // A copy made while the match was live doesn't count once it has finished.
        if let hit = dataCache[game.id], hit.1 == game.state, Date().timeIntervalSince(hit.0) < min(ttl, 3600) { return hit.2 }
        guard let fid = try? await fixtureId(for: game) else { return nil }
        let live = game.state == .live
        let age: TimeInterval = live ? 600 : game.state == .post ? 86_400 * 365 : 3600

        let after: Date? = game.state == .post ? game.date.addingTimeInterval(3 * 3600) : nil
        async let statsJ = try? get("fixtures/statistics?fixture=\(fid)", maxAge: age, notBefore: after)
        async let playersJ = try? get("fixtures/players?fixture=\(fid)", maxAge: age, notBefore: after)
        async let eventsJ = try? get("fixtures/events?fixture=\(fid)", maxAge: age, notBefore: after)
        let stats = await statsJ ?? J(nil), players = await playersJ ?? J(nil), events = await eventsJ ?? J(nil)
        // Just after the whistle the figures can still be missing: don't keep that answer for a year.
        if after != nil, Date().timeIntervalSince(game.date) < 86_400 {
            for (name, answer) in [("statistics", stats), ("players", players), ("events", events)] where answer.array.isEmpty {
                if let url = URL(string: "\(base)/fixtures/\(name)?fixture=\(fid)") { await HTTP.shared.invalidate(url) }
            }
        }

        let teams = stats.array
        let homeTeamId = teams.first?["team"]["id"].int
        let homeName = teams.first?["team"]["name"].string ?? game.home.name
        let awayName = teams.count > 1 ? teams[1]["team"]["name"].str : game.away.name

        // Stats: "Top stats" first (shown above), then everything else.
        func values(_ t: J) -> [String: J] {
            var out: [String: J] = [:]
            for s in t["statistics"].array { out[s["type"].str] = s["value"] }
            return out
        }
        var groups: [(title: String, rows: [FotMobMatch.StatRow])] = []
        var xg: (home: Double, away: Double)?
        if teams.count == 2 {
            let h = values(teams[0]), a = values(teams[1])
            func text(_ v: J?) -> String { v?.string ?? v?.int.map(String.init) ?? v?.double.map { String(format: "%.2f", $0) } ?? "0" }
            func num(_ v: J?) -> Double? {
                if let d = v?.double { return d }
                if let i = v?.int { return Double(i) }
                return v?.string.flatMap { Double($0.replacingOccurrences(of: "%", with: "")) } ?? 0
            }
            let labels: [(String, String)] = [
                ("expected_goals", "Expected goals (xG)"), ("Ball Possession", "Ball possession"), ("Total Shots", "Total shots"),
                ("Shots on Goal", "Shots on target"), ("Shots off Goal", "Shots off target"), ("Blocked Shots", "Blocked shots"),
                ("Shots insidebox", "Shots inside box"), ("Shots outsidebox", "Shots outside box"), ("goals_prevented", "Goals prevented"),
                ("Total passes", "Passes"), ("Passes accurate", "Accurate passes"), ("Passes %", "Pass accuracy"),
                ("Corner Kicks", "Corners"), ("Offsides", "Offsides"), ("Fouls", "Fouls"),
                ("Yellow Cards", "Yellow cards"), ("Red Cards", "Red cards"), ("Goalkeeper Saves", "Saves"),
            ]
            let rows = labels.compactMap { key, title -> FotMobMatch.StatRow? in
                guard h[key] != nil || a[key] != nil else { return nil }
                return FotMobMatch.StatRow(title: title, home: text(h[key]), away: text(a[key]), homeValue: num(h[key]), awayValue: num(a[key]))
            }
            if let x = rows.first(where: { $0.title.hasPrefix("Expected") }), let hx = x.homeValue, let ax = x.awayValue,
               h["expected_goals"]?.string != nil || h["expected_goals"]?.double != nil {
                xg = (hx, ax)
            }
            let top = Set(["Expected goals (xG)", "Ball possession", "Total shots", "Shots on target", "Corners"])
            groups.append(("Top stats", rows.filter { top.contains($0.title) }))
            let rest = rows.filter { !top.contains($0.title) }
            let shots = rest.filter { $0.title.lowercased().contains("shot") || $0.title.contains("Saves") || $0.title.contains("prevented") }
            let passes = rest.filter { $0.title.lowercased().contains("pass") }
            let discipline = rest.filter { !shots.contains($0) && !passes.contains($0) }
            if !shots.isEmpty { groups.append(("Shots", shots)) }
            if !passes.isEmpty { groups.append(("Passes", passes)) }
            if !discipline.isEmpty { groups.append(("Discipline", discipline)) }
        }

        // Ratings.
        var ratings: [FotMobMatch.Rating] = []
        for t in players.array {
            let home = t["team"]["id"].int == homeTeamId
            for p in t["players"].array {
                let s = p["statistics"][0]
                if let r = s["games"]["rating"].string.flatMap(Double.init) ?? s["games"]["rating"].double {
                    ratings.append(FotMobMatch.Rating(name: p["player"]["name"].str, rating: r, home: home, position: s["games"]["position"].string))
                }
            }
        }
        ratings.sort { $0.rating > $1.rating }

        // Events and an events-based momentum line.
        var evs: [FotMobMatch.Event] = []
        var hs = 0, as_ = 0
        for e in events.array {
            let minute = (e["time"]["elapsed"].int ?? 0) + (e["time"]["extra"].int ?? 0)
            let home = e["team"]["id"].int == homeTeamId
            let name = e["player"]["name"].str
            let type = e["type"].str.lowercased(), detail = e["detail"].str.lowercased()
            if type == "goal" {
                if detail.contains("missed") { continue }
                if home { hs += 1 } else { as_ += 1 }
                let kind: FotMobMatch.Event.Kind = detail.contains("own") ? .ownGoal : detail.contains("penalty") ? .penalty : .goal
                evs.append(FotMobMatch.Event(minute: minute, kind: kind, home: home, player: name, score: (hs, as_)))
            } else if type == "card" {
                evs.append(FotMobMatch.Event(minute: minute, kind: detail.contains("red") ? .red : .yellow, home: home, player: name, score: nil))
            }
        }
        evs.sort { $0.minute < $1.minute }
        let momentum = momentumLine(evs, events: events.array, homeTeamId: homeTeamId, game: game)

        let data = FotMobMatch.Data(matchId: fid, homeName: homeName, awayName: awayName, xg: xg, groups: groups, shots: [],
                                    momentum: momentum, ratings: ratings, playerOfTheMatch: ratings.first?.name,
                                    h2h: nil, h2hMatches: [], events: evs)
        if !groups.isEmpty || !ratings.isEmpty { dataCache[game.id] = (Date(), game.state, data) }
        return groups.isEmpty && ratings.isEmpty && evs.isEmpty ? nil : data
    }

    /// Pressure from events: goals, chances (missed penalties), cards and VAR swing the line
    /// towards a side and fade over a few minutes. -100 away ... +100 home.
    private static func momentumLine(_ evs: [FotMobMatch.Event], events: [J], homeTeamId: Int?, game: Game) -> [(minute: Double, value: Double)] {
        var impulses: [(Double, Double)] = []
        for e in evs {
            let sign: Double = e.home ? 1 : -1
            switch e.kind {
            case .goal, .penalty: impulses.append((Double(e.minute), 80 * sign))
            case .ownGoal: impulses.append((Double(e.minute), 60 * sign))
            case .red: impulses.append((Double(e.minute), -55 * sign))
            case .yellow: impulses.append((Double(e.minute), -12 * sign))
            case .bigChance: impulses.append((Double(e.minute), 35 * sign))
            }
        }
        for e in events where e["detail"].str.lowercased().contains("missed") {
            let sign: Double = e["team"]["id"].int == homeTeamId ? 1 : -1
            impulses.append((Double(e["time"]["elapsed"].int ?? 0), 40 * sign))
        }
        guard !impulses.isEmpty else { return [] }
        let end: Double = game.state == .post ? 90 : min(90, max(1, Date().timeIntervalSince(game.date) / 60 - (Date().timeIntervalSince(game.date) > 3600 ? 15 : 0)))
        return stride(from: 0.0, through: end, by: 1.0).map { m in
            var v = 0.0
            for (t, w) in impulses where t <= m { v += w * exp(-(m - t) / 7) }
            return (m, max(-100, min(100, v)))
        }
    }

    // MARK: Head-to-head and quota

    static func headToHead(_ game: Game) async -> FotMobMatch.Data? {
        guard hasKey, let fid = try? await fixtureId(for: game),
              let fx = try? await get("fixtures?id=\(fid)", maxAge: 86_400).array.first else { return nil }
        let h = fx["teams"]["home"]["id"].int ?? 0, a = fx["teams"]["away"]["id"].int ?? 0
        guard let list = try? await get("fixtures/headtohead?h2h=\(h)-\(a)&last=10", maxAge: 86_400 * 3) else { return nil }
        var hw = 0, d = 0, aw = 0
        var matches: [(date: Date?, home: String, away: String, score: String, competition: String)] = []
        for m in list.array where m["fixture"]["status"]["short"].str == "FT" || m["fixture"]["status"]["short"].str == "AET" || m["fixture"]["status"]["short"].str == "PEN" {
            let gh = m["goals"]["home"].int ?? 0, ga = m["goals"]["away"].int ?? 0
            let homeIsH = m["teams"]["home"]["id"].int == h
            let hGoals = homeIsH ? gh : ga, aGoals = homeIsH ? ga : gh
            if hGoals > aGoals { hw += 1 } else if hGoals < aGoals { aw += 1 } else { d += 1 }
            matches.append((ESPNDate.parse(m["fixture"]["date"].string), m["teams"]["home"]["name"].str, m["teams"]["away"]["name"].str,
                            "\(gh) - \(ga)", m["league"]["name"].str))
        }
        guard hw + d + aw > 0 else { return nil }
        matches.sort { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        return FotMobMatch.Data(matchId: fid, homeName: fx["teams"]["home"]["name"].str, awayName: fx["teams"]["away"]["name"].str,
                                xg: nil, groups: [], shots: [], momentum: [], ratings: [], playerOfTheMatch: nil,
                                h2h: (hw, d, aw), h2hMatches: Array(matches.prefix(6)), events: [])
    }

    /// "87 of 100 requests left today", or the API's error.
    static func quota() async -> String {
        guard let key, let url = URL(string: "\(base)/status") else { return "No key" }
        guard let d = try? await HTTP.shared.json(url, maxAge: 0, headers: ["x-apisports-key": key]) else { return "Couldn’t reach API-Football" }
        if let err = d["errors"].dict.values.first?.str ?? d["errors"].array.first?.str, !err.isEmpty { return err }
        let r = d["response"]["requests"]
        guard let used = r["current"].int, let limit = r["limit_day"].int else { return "Unknown" }
        let plan = d["response"]["subscription"]["plan"].string.map { " · \($0) plan" } ?? ""
        return "\(max(0, limit - used)) of \(limit) requests left today\(plan)"
    }
}
