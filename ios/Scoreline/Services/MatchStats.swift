import Foundation

/// Football match data that ESPN doesn't have (from API-Football, with the user's own key):
/// expected goals, detailed stats, momentum, player ratings and head-to-head.
enum MatchStats {
    struct Rating: Hashable {
        let name: String
        let rating: Double
        let home: Bool
        let position: String?
    }

    struct StatRow: Hashable {
        let title: String
        let home: String
        let away: String
        let homeValue: Double?
        let awayValue: Double?
    }

    struct Event: Hashable {
        enum Kind: String { case goal, ownGoal, penalty, yellow, red, bigChance }
        let minute: Int
        let kind: Kind
        let home: Bool
        let player: String
        let score: (Int, Int)?
        static func == (a: Event, b: Event) -> Bool { a.minute == b.minute && a.kind == b.kind && a.player == b.player }
        func hash(into h: inout Hasher) { h.combine(minute); h.combine(kind); h.combine(player) }
    }

    struct Data {
        let matchId: Int
        let homeName: String
        let awayName: String
        let xg: (home: Double, away: Double)?
        let groups: [(title: String, rows: [StatRow])]
        /// Minute -> pressure (-100 away ... +100 home).
        let momentum: [(minute: Double, value: Double)]
        let ratings: [Rating]
        let playerOfTheMatch: String?
        /// Head-to-head: home wins, draws, away wins, and recent meetings.
        let h2h: (home: Int, draws: Int, away: Int)?
        let h2hMatches: [(date: Date?, home: String, away: String, score: String, competition: String)]
        /// Goals, cards and big chances in match order.
        var events: [Event] = []
    }

    private static func normalize(_ s: String) -> [String] {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .init(identifier: "en"))
            .replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: ".", with: " ")
        let skip: Set<String> = ["fc", "afc", "cf", "sc", "the", "club", "de", "1", "sv", "vfl", "vfb", "tsg", "bv", "ac", "as", "rb"]
        return folded.split(separator: " ").map(String.init).filter { $0.count > 1 && !skip.contains($0) }
    }

    /// True if two club names share a meaningful word ("Man City" / "Manchester City" via the alias list).
    static func sameTeam(_ a: String, _ b: String) -> Bool {
        let aliases: [String: String] = ["man": "manchester", "utd": "united", "spurs": "tottenham", "wolves": "wolverhampton",
                                         "gladbach": "monchengladbach", "leverkusen": "leverkusen", "bayern": "bayern",
                                         "inter": "internazionale", "psg": "paris", "nott'm": "nottingham", "forest": "nottingham"]
        func words(_ s: String) -> Set<String> { Set(normalize(s).map { aliases[$0] ?? $0 }) }
        let wa = words(a), wb = words(b)
        if wa.isEmpty || wb.isEmpty { return false }
        // "Manchester City" vs "Manchester United" share "manchester": require the distinctive word too.
        let generic: Set<String> = ["manchester", "united", "city", "real", "athletic", "sporting", "borussia", "eintracht"]
        let shared = wa.intersection(wb)
        return !shared.subtracting(generic).isEmpty || (!shared.isEmpty && wa == wb)
    }
}
