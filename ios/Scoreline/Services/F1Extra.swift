import Foundation

/// Extra Formula 1 data for the race pages: pit stops, lap by lap positions, the standings after a
/// round, winners at the circuit (all Jolpica) and tyre stints (OpenF1, historical data only: its
/// live data is a paid service and is not used). Every piece is optional: a failure hides its card.
extension F1 {
    struct PitStop: Identifiable, Hashable {
        var id: String { "\(driverId)-\(stop)" }
        let driverId: String
        let stop: Int
        let lap: Int
        let duration: String
        var seconds: Double { Double(duration) ?? 9999 }
    }

    /// Positions of every driver after every lap.
    struct LapChart {
        let lapCount: Int
        /// driverId → positions, index 0 is lap 1 (0 when unknown).
        let positions: [String: [Int]]
    }

    struct Stint: Hashable {
        let number: String
        let compound: String
        let start: Int
        let end: Int
    }

    struct CircuitWinner: Identifiable, Hashable {
        var id: String { season }
        let season: String
        let driver: String
        let team: String
    }

    struct AfterRace {
        let drivers: [Standing]
        let teams: [Standing]
    }

    // MARK: Jolpica

    static func pitStops(_ race: Race) async -> [PitStop] {
        let age: TimeInterval = race.isFinished ? 86_400 : 600
        guard let d = try? await get("\(race.season)/\(race.round)/pitstops.json?limit=100", maxAge: age, notBefore: race.resultsSettled) else { return [] }
        let list = d["MRData"]["RaceTable"]["Races"][0]["PitStops"].array
        return list.map { s in
            PitStop(driverId: s["driverId"].str, stop: s["stop"].int ?? 0, lap: s["lap"].int ?? 0, duration: s["duration"].str)
        }
    }

    /// Lap by lap positions. Jolpica pages the laps (100 timings a page), so the pages are read
    /// one after another and merged by lap number.
    static func lapChart(_ race: Race) async -> LapChart? {
        var perDriver: [String: [Int: Int]] = [:]
        var maxLap = 0
        var offset = 0
        var total = 100
        var pages = 0
        while offset < total && pages < 30 {
            let path = "\(race.season)/\(race.round)/laps.json?limit=100&offset=\(offset)"
            guard let d = try? await getRetrying(path, maxAge: 86_400 * 3, notBefore: race.resultsSettled) else { break }
            total = d["MRData"]["total"].int ?? 0
            for lap in d["MRData"]["RaceTable"]["Races"][0]["Laps"].array {
                guard let n = lap["number"].int else { continue }
                maxLap = max(maxLap, n)
                for t in lap["Timings"].array {
                    guard let p = t["position"].int else { continue }
                    perDriver[t["driverId"].str, default: [:]][n] = p
                }
            }
            offset += 100
            pages += 1
        }
        guard maxLap > 1, !perDriver.isEmpty else { return nil }
        var out: [String: [Int]] = [:]
        for (id, laps) in perDriver {
            out[id] = (1...maxLap).map { laps[$0] ?? 0 }
        }
        return LapChart(lapCount: maxLap, positions: out)
    }

    /// Both championships after a round.
    static func standingsAfter(_ race: Race) async -> AfterRace? {
        let base = "\(race.season)/\(race.round)"
        guard let d = try? await get("\(base)/driverStandings.json?limit=100", maxAge: race.isFinished ? 86_400 : 600, notBefore: race.resultsSettled) else { return nil }
        let list = d["MRData"]["StandingsTable"]["StandingsLists"][0]
        let drivers: [Standing] = list["DriverStandings"].array.map { s in
            let team = s["Constructors"][0]
            var out = Standing(id: s["Driver"]["driverId"].str, position: s["position"].str, name: driverName(s["Driver"]),
                               team: team["name"].str, points: s["points"].str, wins: s["wins"].str)
            out.season = race.season
            out.driver = driverRef(s["Driver"], team: team)
            out.teamRef = teamRef(team)
            return out
        }
        guard !drivers.isEmpty else { return nil }
        var teams: [Standing] = []
        if let c = try? await get("\(base)/constructorStandings.json?limit=100", maxAge: race.isFinished ? 86_400 : 600, notBefore: race.resultsSettled) {
            let cl = c["MRData"]["StandingsTable"]["StandingsLists"][0]
            teams = cl["ConstructorStandings"].array.map { s in
                var out = Standing(id: s["Constructor"]["constructorId"].str, position: s["position"].str, name: s["Constructor"]["name"].str,
                                   team: "", points: s["points"].str, wins: s["wins"].str)
                out.season = race.season
                out.teamRef = teamRef(s["Constructor"])
                return out
            }
        }
        return AfterRace(drivers: drivers, teams: teams)
    }

    /// The last winners at a circuit.
    static func circuitWinners(_ race: Race, count: Int = 5) async -> [CircuitWinner] {
        guard !race.circuitId.isEmpty,
              let d = try? await get("circuits/\(race.circuitId)/results/1.json?limit=100", maxAge: 86_400 * 3) else { return [] }
        let list: [CircuitWinner] = d["MRData"]["RaceTable"]["Races"].array.compactMap { (r: J) -> CircuitWinner? in
            let res = r["Results"][0]
            guard res["Driver"]["familyName"].string != nil else { return nil }
            return CircuitWinner(season: r["season"].str, driver: driverName(res["Driver"]), team: res["Constructor"]["name"].str)
        }
        return Array(list.sorted { $0.season > $1.season }.filter { $0.season != race.season }.prefix(count))
    }

    /// Wikipedia picture and text of the circuit.
    static func circuitInfo(_ race: Race) async -> (image: URL?, text: String?)? {
        guard !race.circuitWiki.isEmpty, let s = await Wiki.summary(race.circuitWiki) else { return nil }
        return (s.image, s.extract)
    }

    // MARK: OpenF1 (historical only)

    private static let openF1 = "https://api.openf1.org/v1"

    private static func openF1Get(_ path: String, maxAge: TimeInterval, notBefore: Date? = nil) async throws -> J {
        guard let url = URL(string: "\(openF1)/\(path)") else { throw FetchError.parse("Bad URL") }
        return try await HTTP.shared.json(url, maxAge: maxAge, notBefore: notBefore)
    }

    /// Tyre stints per driver number for a finished race; nil when OpenF1 does not answer.
    static func stints(_ race: Race) async -> [String: [Stint]]? {
        guard race.isFinished, let found = await stintsDebug(race) else { return nil }
        return found.0
    }

    /// Stints and a short description of what OpenF1 answered (for the diagnostics).
    static func stintsDebug(_ race: Race) async -> ([String: [Stint]], String)? {
        let sessions: J
        do { sessions = try await openF1Get("sessions?year=\(race.season)&session_name=Race", maxAge: 86_400) } catch {
            return nil
        }
        let list = sessions.array
        var best: (key: String, gap: TimeInterval)?
        for s in list {
            guard let start = ESPNDate.parse(s["date_start"].str.replacingOccurrences(of: "+00:00", with: "Z")) else { continue }
            let gap = abs(start.timeIntervalSince(race.date))
            if best == nil || gap < best!.gap, let k = s["session_key"].string { best = (k, gap) }
        }
        guard let best, best.gap < 86_400 else { return nil }
        guard let d = try? await openF1Get("stints?session_key=\(best.key)", maxAge: 86_400 * 3, notBefore: race.resultsSettled) else { return nil }
        var out: [String: [Stint]] = [:]
        for s in d.array {
            let n = s["driver_number"].str
            guard !n.isEmpty, let a = s["lap_start"].int, let b = s["lap_end"].int else { continue }
            out[n, default: []].append(Stint(number: n, compound: s["compound"].str.uppercased(), start: a, end: b))
        }
        for k in out.keys { out[k]?.sort { $0.start < $1.start } }
        return out.isEmpty ? nil : (out, "\(list.count) race sessions that year, matched \(best.key), \(out.count) drivers with stints")
    }

    // MARK: Looks

    /// Tyre colours as on the broadcast.
    static func compoundColor(_ c: String) -> String {
        switch c {
        case "SOFT": return "E8002D"
        case "MEDIUM": return "FFD12E"
        case "HARD": return "F2F2F2"
        case "INTERMEDIATE": return "39B54A"
        case "WET": return "2E7DE0"
        default: return "8E8E93"
        }
    }

    static func compoundLetter(_ c: String) -> String {
        switch c {
        case "SOFT": return "S"
        case "MEDIUM": return "M"
        case "HARD": return "H"
        case "INTERMEDIATE": return "I"
        case "WET": return "W"
        default: return "?"
        }
    }
}
