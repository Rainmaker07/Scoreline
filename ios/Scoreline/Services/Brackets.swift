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
}

struct BracketRound: Identifiable, Hashable {
    var id: String { name }
    let name: String
    var ties: [BracketTie]
}

enum Brackets {
    /// Leagues with a bracket.
    static func has(_ league: League) -> Bool {
        league.isCup || league.isUEFA || ["wc", "euro", "unl", "nba", "mlb"].contains(league.id)
    }

    static func load(_ league: League) async throws -> [BracketRound] {
        switch league.family {
        case .basketball, .baseball: return try await playoffs(league)
        default: return try await football(league)
        }
    }

    // MARK: Football

    private static func isKnockout(_ label: String) -> Bool {
        let l = label.lowercased()
        if l.contains("3rd") || l.contains("third") || l.contains("league") || l.contains("group") { return false }
        return l.contains("16") || l.contains("32") || l.contains("quarter") || l.contains("semi") || l.contains("final")
    }

    static func football(_ league: League) async throws -> [BracketRound] {
        let rounds = try await ESPN.cupRounds(league).filter { isKnockout($0.label) && $0.start <= Date().addingTimeInterval(86_400 * 120) }
        var out: [BracketRound] = []
        for r in rounds {
            let games = (try? await ESPN.cupGames(league, round: r)) ?? []
            out.append(BracketRound(name: r.label, ties: ties(from: games, series: false)))
        }
        return order(out.filter { !$0.ties.isEmpty || $0.name.lowercased().contains("final") })
    }

    // MARK: Playoffs

    static func playoffs(_ league: League) async throws -> [BracketRound] {
        let cal = Calendar.current
        let now = Date()
        let year = cal.component(.year, from: now)
        // NBA: mid-April to late June; MLB: end of September to early November.
        let window: (Int, Int, Int, Int) = league.id == "nba" ? (4, 12, 6, 25) : (9, 29, 11, 5)
        var y = year
        if let start = cal.date(from: DateComponents(year: year, month: window.0, day: window.1)), now < start { y -= 1 }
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
            let teamOrder = next.flatMap { [$0.a.id, $0.b.id] }
            func pos(_ t: BracketTie) -> Int {
                let ids = [t.a.id, t.b.id]
                return teamOrder.firstIndex { ids.contains($0) } ?? Int.max
            }
            out[r].ties.sort { pos($0) < pos($1) }
        }
        return out
    }
}
