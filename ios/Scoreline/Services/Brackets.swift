import Foundation

/// Knockout brackets: football cups and tournaments (rounds from ESPN's calendar, two-legged
/// ties added up) and NBA / MLB playoffs (series from the postseason games).
struct BracketTie: Identifiable, Hashable {
    let id: String
    let a: Side
    let b: Side
    /// Aggregate goals (football) or series wins (NBA, MLB).
    let scoreA: Int?
    let scoreB: Int?
    /// 0 = a, 1 = b, nil = not decided.
    let winner: Int?
    let games: [Game]
    let note: String?
    /// A round ESPN hasn't scheduled yet.
    var isPlaceholder: Bool { games.isEmpty && a.id.isEmpty }
}

struct BracketRound: Identifiable, Hashable {
    var id: String { name }
    let name: String
    var ties: [BracketTie]
}

enum Brackets {
    /// Leagues with a bracket.
    static func has(_ league: League) -> Bool {
        league.isCup || league.isUEFA || ["wc", "euro", "unl", "afcon", "copa", "nba", "mlb"].contains(league.id)
    }

    /// `season` forces a playoff year (NBA / MLB); the data checks use it off-season.
    static func load(_ league: League, season: Int? = nil) async throws -> [BracketRound] {
        switch league.family {
        case .basketball, .baseball: return try await playoffs(league, season: season)
        default: return try await football(league)
        }
    }

    // MARK: Visibility

    private static let visibility = LockedCache<String, (visible: Bool, at: Date)>()

    /// The last answer of `isVisible` (nil if not asked yet), so a page doesn't flicker.
    static func cachedVisible(_ league: League) -> Bool? { visibility[league.id]?.visible }

    private static func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d)) ?? .distantPast
    }

    /// NBA / MLB: the playoff year whose bracket is on show. It appears when the playoff window
    /// opens and stays until the next season starts (NBA late October, MLB late March).
    static func playoffSeason(_ league: League, now: Date = Date()) -> Int? {
        let y = Calendar.current.component(.year, from: now)
        if league.id == "nba" {
            return now >= date(y, 4, 12) && now < date(y, 10, 20) ? y : nil
        }
        if now >= date(y, 9, 29) { return y }
        if now < date(y, 3, 25) { return y - 1 }
        return nil
    }

    /// The most recent playoffs that are over (for the data checks).
    static func lastFinishedSeason(_ league: League, now: Date = Date()) -> Int {
        let y = Calendar.current.component(.year, from: now)
        let end = league.id == "nba" ? date(y, 6, 25) : date(y, 11, 5)
        return now > end ? y : y - 1
    }

    /// A football bracket belongs to the current edition: club cups until the next edition's first
    /// games (UEFA July, domestic cups August, Nations League September), World Cup until the
    /// next qualifiers (about September of the year after), EURO until March three years later.
    private static func isCurrent(_ league: League, latest: Date, now: Date) -> Bool {
        let cal = Calendar.current
        let ly = cal.component(.year, from: latest)
        func lastStart(_ month: Int) -> Date {
            let y = cal.component(.year, from: now)
            let d = date(y, month, 1)
            return d <= now ? d : date(y - 1, month, 1)
        }
        switch league.id {
        case "wc": return now < date(ly + 1, 9, 1)
        case "euro": return now < date(ly + 3, 3, 1)
        case "afcon", "copa": return now < date(ly, 9, 1)
        case "unl": return latest >= lastStart(9)
        default:
            if league.isUEFA { return latest >= lastStart(7) }
            if league.isCup { return latest >= lastStart(8) }
            return true
        }
    }

    /// Whether the league's Bracket tab should show: only once this season's knockout stage has a
    /// game between named teams. Answers are kept for an hour; a failed load keeps the old answer.
    static func isVisible(_ league: League) async -> Bool {
        guard has(league) else { return false }
        if let c = visibility[league.id], Date().timeIntervalSince(c.at) < 3600 { return c.visible }
        var result = false
        do {
            if league.family == .basketball || league.family == .baseball {
                if playoffSeason(league) != nil {
                    result = try await playoffs(league, season: nil).contains { !$0.ties.isEmpty }
                }
            } else {
                let ties = try await football(league).flatMap(\.ties).filter { !$0.isPlaceholder }
                if let latest = ties.flatMap(\.games).map(\.date).max() {
                    result = isCurrent(league, latest: latest, now: Date())
                }
            }
        } catch {
            return visibility[league.id]?.visible ?? false
        }
        visibility[league.id] = (result, Date())
        return result
    }

    // MARK: Football

    private static func isThirdPlace(_ label: String) -> Bool {
        let l = label.lowercased()
        return l.contains("3rd") || l.contains("third")
    }

    private static func isKnockout(_ label: String) -> Bool {
        let l = label.lowercased()
        if isThirdPlace(l) || l.contains("league") || l.contains("group") { return false }
        return l.contains("16") || l.contains("32") || l.contains("quarter") || l.contains("semi") || l.contains("final")
            || l.contains("knockout") || l.contains("playoff")
    }

    /// Ties a round has once complete ("Round of 16" = 8, "Quarterfinals" = 4 ...).
    private static func expectedTies(_ label: String) -> Int? {
        let l = label.lowercased()
        if isThirdPlace(l) { return 1 }
        if l.contains("round of "), let n = Int(l.components(separatedBy: "round of ").last?.prefix(while: \.isNumber) ?? "") { return n / 2 }
        if l.contains("quarter") { return 4 }
        if l.contains("semi") { return 2 }
        if l.contains("knockout") || l.contains("playoff") { return 8 }
        if l.contains("final") { return 1 }
        return nil
    }

    private static let tbd = Side(id: "", name: "TBD", short: "TBD", abbr: "TBD", logo: nil, color: nil, altColor: nil,
                                  score: nil, winner: nil, record: nil, linescores: [], isHome: false)

    static func football(_ league: League) async throws -> [BracketRound] {
        let rounds = try await ESPN.cupRounds(league).filter { isKnockout($0.label) || isThirdPlace($0.label) }
        // All rounds at once.
        var perRound = await withTaskGroup(of: (Int, [Game]).self) { group -> [[Game]] in
            for (i, r) in rounds.enumerated() {
                group.addTask { (i, (try? await ESPN.cupGames(league, round: r)) ?? []) }
            }
            var all = [[Game]](repeating: [], count: rounds.count)
            for await (i, games) in group { all[i] = games }
            return all
        }

        if ["wc", "euro", "afcon", "copa"].contains(league.id) {
            // One match per tie and ESPN's round windows overlap, so assign the games by order:
            // the first 16 matches are the round of 32, the next 8 the round of 16, and so on.
            var seen = Set<String>()
            var pool = perRound.flatMap { $0 }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }.filter { seen.insert($0.id).inserted }
            perRound = rounds.map { r in
                let n = expectedTies(r.label) ?? pool.count
                let part = Array(pool.prefix(n))
                pool.removeFirst(part.count)
                return part
            }
        } else {
            // A game that sits in two overlapping windows counts once.
            var seen = Set<String>()
            perRound = perRound.map { $0.filter { seen.insert($0.id).inserted } }
        }

        var out: [BracketRound] = []
        for (r, games) in zip(rounds, perRound) where !isThirdPlace(r.label) {
            var ties = Self.ties(from: games, series: false)
            // Rounds ESPN hasn't scheduled yet show as empty (TBD) ties.
            if let n = expectedTies(r.label), ties.count < n {
                for i in ties.count..<n {
                    ties.append(BracketTie(id: "tbd-\(r.label)-\(i)", a: tbd, b: tbd, scoreA: nil, scoreB: nil, winner: nil, games: [], note: nil))
                }
            }
            out.append(BracketRound(name: r.label, ties: ties))
        }
        return order(out.filter { !$0.ties.isEmpty })
    }

    // MARK: Playoffs

    static func playoffs(_ league: League, season: Int?) async throws -> [BracketRound] {
        let cal = Calendar.current
        let now = Date()
        // NBA: mid-April to late June; MLB: end of September to early November.
        let window: (Int, Int, Int, Int) = league.id == "nba" ? (4, 12, 6, 25) : (9, 29, 11, 5)
        guard let y = season ?? playoffSeason(league, now: now) else { return [] }
        guard let from = cal.date(from: DateComponents(year: y, month: window.0, day: window.1)),
              let to0 = cal.date(from: DateComponents(year: y, month: window.2, day: window.3)) else { return [] }
        let to = min(to0, now.addingTimeInterval(86_400 * 2))
        var days: [Date] = []
        var d = from
        while d <= to { days.append(d); d = cal.date(byAdding: .day, value: 1, to: d)! }
        let games = try await GameFeed.days(league, days).filter { g in
            let n = (g.note ?? "").lowercased()
            return n.contains("game") && !n.contains("play-in") && !n.contains("preseason")
        }
        // "East 1st Round - Game 3" -> "East 1st Round"
        func roundName(_ g: Game) -> String {
            (g.note ?? "").components(separatedBy: " - ").first?.trimmingCharacters(in: .whitespaces) ?? "Playoffs"
        }
        var byRound: [String: [Game]] = [:]
        var firstDate: [String: Date] = [:]
        for g in games {
            let r = roundName(g)
            byRound[r, default: []].append(g)
            firstDate[r] = min(firstDate[r] ?? g.date, g.date)
        }
        let names = byRound.keys.sorted { (firstDate[$0] ?? now, $0) < (firstDate[$1] ?? now, $1) }
        let out = names.map { BracketRound(name: $0, ties: ties(from: byRound[$0] ?? [], series: true)) }
        return order(mergeConferences(out))
    }

    /// NBA: "East 1st Round" + "West 1st Round" -> "1st Round" (East ties first).
    private static func mergeConferences(_ rounds: [BracketRound]) -> [BracketRound] {
        var merged: [BracketRound] = []
        for r in rounds {
            let base = r.name.replacingOccurrences(of: "East ", with: "").replacingOccurrences(of: "West ", with: "")
            if let i = merged.firstIndex(where: { $0.name == base }) { merged[i].ties += r.ties }
            else { merged.append(BracketRound(name: base, ties: r.ties)) }
        }
        return merged
    }

    // MARK: Ties

    static func ties(from games: [Game], series: Bool) -> [BracketTie] {
        var groups: [String: [Game]] = [:]
        var keys: [String] = []
        for g in games.sorted(by: { $0.date < $1.date }) where !g.home.id.isEmpty && !g.away.id.isEmpty {
            let key = [g.home.id, g.away.id].sorted().joined(separator: "-")
            if groups[key] == nil { keys.append(key) }
            groups[key, default: []].append(g)
        }
        return keys.compactMap { key in
            guard let gs = groups[key], let first = gs.first else { return nil }
            let a = first.home, b = first.away
            var sa = 0, sb = 0
            var played = false
            for g in gs where g.state != .pre {
                played = true
                let mine = g.home.id == a.id ? g.home : g.away
                let theirs = g.home.id == a.id ? g.away : g.home
                if series {
                    if g.state == .post {
                        if mine.winner == true { sa += 1 } else if theirs.winner == true { sb += 1 }
                        else if (Int(mine.score ?? "") ?? 0) > (Int(theirs.score ?? "") ?? 0) { sa += 1 } else { sb += 1 }
                    }
                } else {
                    sa += Int(mine.score ?? "") ?? 0
                    sb += Int(theirs.score ?? "") ?? 0
                }
            }
            var winner: Int?
            let last = gs.last!
            if series {
                let target = seriesLength(gs) / 2 + 1
                if sa >= target { winner = 0 } else if sb >= target { winner = 1 }
            } else if last.state == .post {
                // The last leg's winner flag covers extra time and penalties.
                let lastA = last.home.id == a.id ? last.home : last.away
                let lastB = last.home.id == a.id ? last.away : last.home
                if lastA.winner == true { winner = 0 } else if lastB.winner == true { winner = 1 }
                else if sa != sb { winner = sa > sb ? 0 : 1 }
            }
            return BracketTie(id: key, a: a, b: b, scoreA: played ? sa : nil, scoreB: played ? sb : nil,
                              winner: winner, games: gs, note: last.note)
        }
    }

    /// Best of 3/5/7 from ESPN's notes ("ALDS - Game 4" -> 5).
    private static func seriesLength(_ gs: [Game]) -> Int {
        let n = (gs.first?.note ?? "").uppercased()
        if n.contains("WILD CARD") { return 3 }
        if n.contains("ALDS") || n.contains("NLDS") || n.contains("DIVISION SERIES") { return 5 }
        return 7
    }

    /// Orders each round so that the two ties feeding a later tie sit next to each other.
    static func order(_ rounds: [BracketRound]) -> [BracketRound] {
        guard rounds.count > 1 else { return rounds }
        var out = rounds
        for r in stride(from: out.count - 2, through: 0, by: -1) {
            let next = out[r + 1].ties
            let teamOrder = next.flatMap { [$0.a.id, $0.b.id] }.filter { !$0.isEmpty }
            func pos(_ t: BracketTie) -> Int {
                let ids = [t.a.id, t.b.id].filter { !$0.isEmpty }
                return teamOrder.firstIndex { ids.contains($0) } ?? Int.max
            }
            out[r].ties.sort { pos($0) < pos($1) }
        }
        return out
    }
}
