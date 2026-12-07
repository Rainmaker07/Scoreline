import Foundation

/// Formula 1 from Jolpica (the public Ergast-compatible API, api.jolpi.ca): calendar, race,
/// sprint and qualifying results, driver and constructor standings.
enum F1 {
    static let base = "https://api.jolpi.ca/ergast/f1"

    struct Race: Identifiable, Hashable {
        let id: String
        let season: String
        let round: String
        let name: String
        let circuit: String
        let place: String
        let date: Date
        var isFinished: Bool { date.addingTimeInterval(3 * 3600) < Date() }
    }

    struct Row: Identifiable, Hashable {
        let id: String
        let position: String
        let driver: String
        let team: String
        let detail: String
        let points: String
    }

    struct Session: Identifiable, Hashable {
        var id: String { name }
        let name: String
        let rows: [Row]
    }

    struct Standing: Identifiable, Hashable {
        let id: String
        let position: String
        let name: String
        let team: String
        let points: String
        let wins: String
    }

    private static func get(_ path: String, maxAge: TimeInterval) async throws -> J {
        guard let url = URL(string: "\(base)/\(path)") else { throw FetchError.parse("Bad URL") }
        return try await HTTP.shared.json(url, maxAge: maxAge)
    }

    private static func driverName(_ d: J) -> String {
        [d["givenName"].str, d["familyName"].str].filter { !$0.isEmpty }.joined(separator: " ")
    }

    // MARK: Calendar

    static func races() async throws -> [Race] {
        let d = try await get("current.json?limit=100", maxAge: 3600)
        let list = d["MRData"]["RaceTable"]["Races"].array.compactMap { r -> Race? in
            guard let date = ESPNDate.parse("\(r["date"].str)T\(r["time"].string ?? "12:00:00Z")") else { return nil }
            let loc = r["Circuit"]["Location"]
            let place = [loc["locality"].str, loc["country"].str].filter { !$0.isEmpty }.joined(separator: ", ")
            return Race(id: "\(r["season"].str)-\(r["round"].str)", season: r["season"].str, round: r["round"].str,
                        name: r["raceName"].str, circuit: r["Circuit"]["circuitName"].str, place: place, date: date)
        }
        guard !list.isEmpty else { throw FetchError.parse("No Formula 1 calendar") }
        return list.sorted { $0.date < $1.date }
    }

    // MARK: Results

    private static func resultRows(_ list: [J], timed: Bool) -> [Row] {
        list.map { r in
            let d = r["Driver"]
            let time = r["Time"]["time"].str
            let bestQuali = [r["Q3"].str, r["Q2"].str, r["Q1"].str].first(where: { !$0.isEmpty }) ?? ""
            let detail = timed ? (time.isEmpty ? r["status"].str : time) : bestQuali
            return Row(id: d["driverId"].str + r["position"].str, position: r["positionText"].string ?? r["position"].str,
                       driver: driverName(d), team: r["Constructor"]["name"].str, detail: detail,
                       points: r["points"].str)
        }
    }

    /// Race, sprint and qualifying of a weekend, whichever have results.
    static func sessions(_ race: Race) async throws -> [Session] {
        let age: TimeInterval = race.isFinished ? 86_400 : 300
        let base = "\(race.season)/\(race.round)"
        var out: [Session] = []
        if let d = try? await get("\(base)/results.json?limit=40", maxAge: age) {
            let rows = resultRows(d["MRData"]["RaceTable"]["Races"][0]["Results"].array, timed: true)
            if !rows.isEmpty { out.append(Session(name: "Race", rows: rows)) }
        }
        if let d = try? await get("\(base)/qualifying.json?limit=40", maxAge: age) {
            let rows = resultRows(d["MRData"]["RaceTable"]["Races"][0]["QualifyingResults"].array, timed: false)
            if !rows.isEmpty { out.append(Session(name: "Qualifying", rows: rows)) }
        }
        if let d = try? await get("\(base)/sprint.json?limit=40", maxAge: age) {
            let rows = resultRows(d["MRData"]["RaceTable"]["Races"][0]["SprintResults"].array, timed: true)
            if !rows.isEmpty { out.append(Session(name: "Sprint", rows: rows)) }
        }
        return out
    }

    // MARK: Standings

    static func driverStandings() async throws -> [Standing] {
        let d = try await get("current/driverStandings.json?limit=100", maxAge: 1800)
        return d["MRData"]["StandingsTable"]["StandingsLists"][0]["DriverStandings"].array.map { s in
            Standing(id: s["Driver"]["driverId"].str, position: s["position"].str, name: driverName(s["Driver"]),
                     team: s["Constructors"][0]["name"].str, points: s["points"].str, wins: s["wins"].str)
        }
    }

    static func constructorStandings() async throws -> [Standing] {
        let d = try await get("current/constructorStandings.json?limit=100", maxAge: 1800)
        return d["MRData"]["StandingsTable"]["StandingsLists"][0]["ConstructorStandings"].array.map { s in
            Standing(id: s["Constructor"]["constructorId"].str, position: s["position"].str, name: s["Constructor"]["name"].str,
                     team: "", points: s["points"].str, wins: s["wins"].str)
        }
    }

    // MARK: Status

    static func status() async -> String? {
        guard let list = try? await races() else { return nil }
        let cal = Calendar.current
        if list.contains(where: { cal.isDateInToday($0.date) }) { return "Race day" }
        if let next = list.first(where: { $0.date > Date() }) { return "Next: \(Fmt.day(next.date))" }
        return "Off Season"
    }
}
