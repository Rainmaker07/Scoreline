import Foundation

/// Biathlon: the World Cup and World Championships from Wikipedia's season article.
///
/// The IBU's results service (biathlonresults.com) answers every request from the app with
/// HTTP 401 and an empty body (checked in CI, 1.8.1): it needs authorization we don't have, so it
/// is switched off, like FotMob. The code below stays in case the IBU opens it up.
enum Biathlon {
    static let ibuEnabled = false

    static let base = "https://biathlonresults.com/modules/sportapi/api"

    struct Event: Identifiable, Hashable {
        let id: String
        let name: String
        let place: String
        let nation: String
        let start: Date
        let end: Date
        var isWorlds: Bool { name.lowercased().contains("championships") }
        var isFinished: Bool { end.addingTimeInterval(86_400) < Date() }
        var isCurrent: Bool { start.addingTimeInterval(-86_400) <= Date() && !isFinished }
    }

    struct Race: Identifiable, Hashable {
        let id: String
        let title: String
        let discipline: String
        let category: String
        let start: Date?
        let status: String
        let isLive: Bool
        var isRelay: Bool { discipline == "RL" || discipline == "SR" || title.lowercased().contains("relay") }
        var hasResults: Bool { isLive || status.lowercased().contains("result") || status.lowercased().contains("official") }
    }

    struct Result: Identifiable, Hashable {
        let id: String
        let rank: String
        let name: String
        let nation: String
        let shooting: String?
        let time: String?
        let behind: String?
    }

    struct Cup: Identifiable, Hashable {
        let id: String
        let name: String
        var isMen: Bool { id.contains("__SM") || name.lowercased().hasPrefix("men") }
        var isWomen: Bool { id.contains("__SW") || name.lowercased().hasPrefix("women") }
        var isTotal: Bool { id.hasSuffix("TS") || name.lowercased().contains("total") || name.lowercased().contains("overall") }
        var isNations: Bool { id.hasSuffix("NC") || name.lowercased().contains("nation") }
        var isRelay: Bool { id.hasSuffix("RL") || id.hasSuffix("MX") || name.lowercased().contains("relay") }
    }

    struct Standing: Identifiable, Hashable {
        let id: String
        let rank: String
        let name: String
        let nation: String
        let points: String
    }

    /// "2627" for the 2026/27 season (seasons run November to March).
    static var seasonId: String {
        let c = Calendar.current.dateComponents([.year, .month], from: Date())
        let y = (c.month ?? 1) >= 7 ? (c.year ?? 2026) : (c.year ?? 2026) - 1
        return String(format: "%02d%02d", y % 100, (y + 1) % 100)
    }

    static var seasonLabel: String {
        let s = seasonId
        return "20\(s.prefix(2))/\(s.suffix(2))"
    }

    private static func get(_ path: String, maxAge: TimeInterval) async throws -> J {
        guard ibuEnabled else { throw FetchError.parse("IBU results are switched off (HTTP 401)") }
        guard let url = URL(string: "\(base)/\(path)") else { throw FetchError.parse("Bad URL") }
        return try await HTTP.shared.json(url, maxAge: maxAge)
    }

    // MARK: Calendar

    static func events() async throws -> [Event] {
        let d = try await get("Events?SeasonId=\(seasonId)&Level=1", maxAge: 3600)
        let list = d.array.compactMap { e -> Event? in
            guard let start = ESPNDate.parse(e["StartDate"].string), let end = ESPNDate.parse(e["EndDate"].string) else { return nil }
            let place = e["ShortDescription"].string ?? e["Organizer"].str
            return Event(id: e["EventId"].str, name: e["Description"].str, place: place,
                         nation: e["Nat"].string ?? e["Organizer"].str, start: start, end: end)
        }
        guard !list.isEmpty else { throw FetchError.parse("No IBU events") }
        return list.sorted { $0.start < $1.start }
    }

    static func races(_ event: Event) async throws -> [Race] {
        let d = try await get("Competitions?EventId=\(event.id)", maxAge: event.isFinished ? 86_400 : 120)
        return d.array.map { c in
            Race(id: c["RaceId"].str,
                 title: c["ShortDescription"].string ?? c["Description"].str,
                 discipline: c["DisciplineId"].str,
                 category: c["catId"].string ?? c["CatId"].str,
                 start: ESPNDate.parse(c["StartTime"].string),
                 status: c["StatusText"].str,
                 isLive: c["IsLive"].bool == true)
        }
        .sorted { ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture) }
    }

    static func results(_ race: Race) async throws -> [Result] {
        let d = try await get("Results?RaceId=\(race.id)", maxAge: race.isLive ? 30 : 600)
        let team = d["IsTeam"].bool == true
        return d["Results"].array.compactMap { r in
            // Relays list the team and then each leg; keep the team rows.
            if team, (r["Leg"].int ?? 0) > 0 { return nil }
            let rank = r["Rank"].string ?? r["Rk"].int.map(String.init) ?? r["IRM"].str
            let name = r["Name"].string ?? r["ShortName"].str
            return Result(id: r["IBUId"].string ?? "\(r["Bib"].str)-\(name)", rank: rank, name: displayName(name),
                          nation: r["Nat"].str,
                          shooting: r["ShootingTotal"].string.map { total in r["Shootings"].string.map { "\(total) (\($0))" } ?? total },
                          time: r["TotalTime"].string ?? r["Result"].string,
                          behind: r["Behind"].string.flatMap { $0 == "0.0" || $0.isEmpty ? nil : ($0.hasPrefix("+") ? $0 : "+\($0)") })
        }
    }

    /// "BOE Johannes Thingnes" -> "Johannes Thingnes Bø"-style: given names first, surname in title case.
    static func displayName(_ s: String) -> String {
        let parts = s.split(separator: " ").map(String.init)
        let surname = parts.prefix { $0 == $0.uppercased() && $0.count > 1 && $0.contains(where: \.isLetter) }
        guard !surname.isEmpty, surname.count < parts.count else { return s }
        let given = parts.dropFirst(surname.count)
        return (given + surname.map { $0.capitalized }).joined(separator: " ")
    }

    // MARK: Standings

    static func cups() async throws -> [Cup] {
        let d = try await get("Cups?SeasonId=\(seasonId)", maxAge: 86_400)
        let list = d.array.map { Cup(id: $0["CupId"].str, name: $0["Description"].string ?? $0["ShortDescription"].str) }
            .filter { $0.id.contains("SWRLCP") }
        guard !list.isEmpty else { throw FetchError.parse("No IBU cups") }
        return list
    }

    static func standings(_ cup: Cup) async throws -> [Standing] {
        let d = try await get("CupResults?CupId=\(cup.id)", maxAge: 1800)
        return d["Rows"].array.map { r in
            let name = r["Name"].string ?? r["ShortName"].str
            return Standing(id: r["IBUId"].string ?? name, rank: r["Rank"].str, name: displayName(name),
                            nation: r["Nat"].str, points: r["Score"].string ?? r["Points"].str)
        }
    }

    // MARK: Fallback and status

    static var wikiTitle: String { "\(seasonLabel.prefix(4))–\(seasonLabel.suffix(2)) Biathlon World Cup" }

    static func wikiSections() async throws -> [WikiSectionTables] {
        try await WikiEvents.sections(wikiTitle, finished: false)
    }

    static func flag(_ nat: String) -> URL? {
        nat.isEmpty ? nil : URL(string: "https://a.espncdn.com/i/teamlogos/countries/500/\(nat.lowercased()).png")
    }

    static func status() async -> String? {
        guard let list = try? await events() else { return nil }
        if let now = list.first(where: \.isCurrent) { return now.place }
        if let next = list.first(where: { $0.start > Date() }) { return "Next: \(next.place) \(Fmt.day(next.start))" }
        return nil
    }
}
