import Foundation

/// Formula 1 from Jolpica (the public Ergast-compatible API, api.jolpi.ca): calendar with the
/// weekend schedule, race, sprint and qualifying results, driver and constructor standings,
/// driver and team profiles. There is no live timing in this API: sessions appear as soon as
/// Jolpica has the results.
enum F1 {
    static let base = "https://api.jolpi.ca/ergast/f1"

    struct ScheduleItem: Hashable {
        let name: String
        let date: Date
    }

    struct Race: Identifiable, Hashable {
        let id: String
        let season: String
        let round: String
        let name: String
        let circuit: String
        let place: String
        let date: Date
        var schedule: [ScheduleItem] = []
        var circuitId = ""
        var circuitWiki = ""
        var latitude: Double? = nil
        var longitude: Double? = nil
        var isFinished: Bool { date.addingTimeInterval(3 * 3600) < Date() }
        /// For cached results: a copy saved before this may be from during the race.
        var resultsSettled: Date? { isFinished ? date.addingTimeInterval(4 * 3600) : nil }
        /// Days after the race: nothing changes any more.
        var isSettled: Bool { date.addingTimeInterval(3 * 86_400) < Date() }
        /// How long results may be reused: briefly until they are surely published.
        var resultsAge: TimeInterval { isSettled ? 86_400 : 300 }
        var isLive: Bool { date <= Date() && !isFinished }
    }

    /// A driver as the pages need to open him: who, which team, where the photo is.
    struct DriverRef: Hashable {
        let id: String
        let name: String
        let short: String
        let team: String
        let teamId: String
        let wiki: String
        let nationality: String
        let number: String
    }

    struct TeamRef: Hashable {
        let id: String
        let name: String
        let wiki: String
    }

    struct Row: Identifiable, Hashable {
        let id: String
        let position: String
        let driver: DriverRef
        let team: String
        let detail: String
        let points: String
        var grid = ""
        var laps = ""
        var status = ""
        var fastest = false
        var raceNumber = ""
        var fastestLap = ""
        var fastestLapNo = ""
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
        var season = ""
        var driver: DriverRef?
        var teamRef: TeamRef?
    }

    struct Rankings {
        let season: String
        let drivers: [Standing]
        let teams: [Standing]
    }

    /// One race of a driver's season.
    struct RaceLine: Identifiable, Hashable {
        var id: String { race.id }
        let race: Race
        let grid: String
        let position: String
        let points: String
        let status: String
        let time: String
        let fastest: Bool
    }

    /// One race of a team's season: both drivers.
    struct TeamRaceLine: Identifiable, Hashable {
        var id: String { race.id }
        let race: Race
        let entries: [Row]
    }

    struct SeasonLine: Identifiable, Hashable {
        var id: String { season }
        let season: String
        let position: String
        let points: String
        let wins: String
        let team: String
    }

    struct DriverProfile {
        let standing: Standing?
        let results: [RaceLine]
        let seasons: [SeasonLine]
        let about: String?
    }

    struct TeamProfile {
        let standing: Standing?
        let drivers: [Standing]
        let results: [TeamRaceLine]
        let seasons: [SeasonLine]
        let about: String?
    }

    static func get(_ path: String, maxAge: TimeInterval, notBefore: Date? = nil) async throws -> J {
        guard let url = URL(string: "\(base)/\(path)") else { throw FetchError.parse("Bad URL") }
        return try await HTTP.shared.json(url, maxAge: maxAge, notBefore: notBefore)
    }

    /// Jolpica limits the request rate: one more try after a short wait before giving up.
    static func getRetrying(_ path: String, maxAge: TimeInterval, notBefore: Date? = nil) async throws -> J {
        do { return try await get(path, maxAge: maxAge, notBefore: notBefore) } catch {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            return try await get(path, maxAge: maxAge, notBefore: notBefore)
        }
    }

    /// The last six seasons of a driver or a team (Jolpica needs a season in the standings URL).
    private static func recentSeasons(driver: String? = nil, team: String? = nil) async -> [SeasonLine] {
        let year = Calendar.current.component(.year, from: Date())
        let years = (0..<6).map { year - $0 }
        var found: [Int: SeasonLine] = [:]
        // Two at a time: Jolpica limits the request rate.
        for start in stride(from: 0, to: years.count, by: 2) {
            await withTaskGroup(of: (Int, SeasonLine?).self) { group in
                for y in years[start..<min(start + 2, years.count)] {
                    group.addTask { (y, await seasonLine(y, current: y == year, driver: driver, team: team)) }
                }
                for await (y, line) in group { if let line { found[y] = line } }
            }
        }
        return years.compactMap { found[$0] }
    }

    private static func seasonLine(_ y: Int, current: Bool, driver: String?, team: String?) async -> SeasonLine? {
        let path: String
        if let driver { path = "\(y)/drivers/\(driver)/driverStandings.json" } else { path = "\(y)/constructors/\(team ?? "")/constructorStandings.json" }
        guard let d = try? await getRetrying(path, maxAge: current ? 1800 : 86_400 * 7) else { return nil }
        let list = d["MRData"]["StandingsTable"]["StandingsLists"][0]
        let s = driver != nil ? list["DriverStandings"][0] : list["ConstructorStandings"][0]
        guard let pos = s["position"].string else { return nil }
        let teams = s["Constructors"].array.map { $0["name"].str }.joined(separator: ", ")
        return SeasonLine(season: list["season"].str.isEmpty ? String(y) : list["season"].str, position: pos,
                          points: s["points"].str, wins: s["wins"].str, team: teams)
    }

    /// What a season request answers (for the data checks).
    static func historyDebug(_ id: String) async -> String {
        let seasons = await recentSeasons(driver: id)
        return "\(seasons.count) seasons: " + seasons.map { "\($0.season) P\($0.position)" }.joined(separator: ", ")
    }

    static func driverName(_ d: J) -> String {
        [d["givenName"].str, d["familyName"].str].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// "K. Antonelli": the last given name ("Andrea Kimi" is known as Kimi) as an initial.
    static func shortName(_ d: J) -> String {
        let family = d["familyName"].str
        guard let initial = d["givenName"].str.split(separator: " ").last?.first else { return family }
        return "\(initial). \(family)"
    }

    /// Wikipedia article title from an Ergast link ("http://en.wikipedia.org/wiki/Kimi_Antonelli").
    static func wikiTitle(_ url: String) -> String {
        guard let part = url.components(separatedBy: "/wiki/").last, part != url else { return "" }
        return part.removingPercentEncoding?.replacingOccurrences(of: "_", with: " ") ?? part
    }

    static func driverRef(_ d: J, team: J) -> DriverRef {
        DriverRef(id: d["driverId"].str, name: driverName(d), short: shortName(d), team: team["name"].str,
                  teamId: team["constructorId"].str, wiki: wikiTitle(d["url"].str),
                  nationality: d["nationality"].str, number: d["permanentNumber"].str)
    }

    static func teamRef(_ c: J) -> TeamRef {
        TeamRef(id: c["constructorId"].str, name: c["name"].str, wiki: wikiTitle(c["url"].str))
    }

    // MARK: Calendar

    private static let scheduleKeys: [(String, String)] = [
        ("FirstPractice", "Practice 1"), ("SecondPractice", "Practice 2"), ("ThirdPractice", "Practice 3"),
        ("SprintQualifying", "Sprint Qualifying"), ("SprintShootout", "Sprint Qualifying"),
        ("Sprint", "Sprint"), ("Qualifying", "Qualifying"),
    ]

    static func parseRace(_ r: J) -> Race? {
        guard let date = ESPNDate.parse("\(r["date"].str)T\(r["time"].string ?? "12:00:00Z")") else { return nil }
        let loc = r["Circuit"]["Location"]
        let place = [loc["locality"].str, loc["country"].str].filter { !$0.isEmpty }.joined(separator: ", ")
        var items: [ScheduleItem] = []
        for (key, name) in scheduleKeys {
            let s = r[key]
            if let day = s["date"].string, let d = ESPNDate.parse("\(day)T\(s["time"].string ?? "12:00:00Z")") {
                items.append(ScheduleItem(name: name, date: d))
            }
        }
        items.append(ScheduleItem(name: "Race", date: date))
        var race = Race(id: "\(r["season"].str)-\(r["round"].str)", season: r["season"].str, round: r["round"].str,
                        name: r["raceName"].str, circuit: r["Circuit"]["circuitName"].str, place: place, date: date,
                        schedule: items.sorted { $0.date < $1.date })
        race.circuitId = r["Circuit"]["circuitId"].str
        race.circuitWiki = wikiTitle(r["Circuit"]["url"].str)
        race.latitude = Double(loc["lat"].str)
        race.longitude = Double(loc["long"].str)
        return race
    }

    /// Between New Year and the new season's data, Jolpica answers "current" with nothing:
    /// the calendar and the standings then show last season, labelled with its year.
    private static var lastSeason: Int { Calendar.current.component(.year, from: Date()) - 1 }

    static func races() async throws -> [Race] {
        var list = try await get("current.json?limit=100", maxAge: 3600)["MRData"]["RaceTable"]["Races"].array.compactMap(parseRace)
        if list.isEmpty {
            list = try await get("\(lastSeason).json?limit=100", maxAge: 3600)["MRData"]["RaceTable"]["Races"].array.compactMap(parseRace)
        }
        guard !list.isEmpty else { throw FetchError.parse("No Formula 1 calendar") }
        return list.sorted { $0.date < $1.date }
    }

    /// First race of next season's calendar, once Jolpica has it.
    static func firstRace(ofSeason season: Int) async -> Race? {
        guard let d = try? await get("\(season).json?limit=100", maxAge: 3600) else { return nil }
        return d["MRData"]["RaceTable"]["Races"].array.compactMap(parseRace).min { $0.date < $1.date }
    }

    // MARK: Results

    static func resultRows(_ list: [J], timed: Bool) -> [Row] {
        list.map { r in
            let d = r["Driver"]
            let time = r["Time"]["time"].str
            let bestQuali = [r["Q3"].str, r["Q2"].str, r["Q1"].str].first(where: { !$0.isEmpty }) ?? ""
            let detail = timed ? (time.isEmpty ? r["status"].str : time) : bestQuali
            var row = Row(id: d["driverId"].str + r["position"].str, position: r["positionText"].string ?? r["position"].str,
                          driver: driverRef(d, team: r["Constructor"]), team: r["Constructor"]["name"].str, detail: detail,
                          points: r["points"].str, grid: r["grid"].str, laps: r["laps"].str, status: r["status"].str,
                          fastest: r["FastestLap"]["rank"].str == "1")
            row.raceNumber = r["number"].str
            row.fastestLap = r["FastestLap"]["Time"]["time"].str
            row.fastestLapNo = r["FastestLap"]["lap"].str
            return row
        }
    }

    /// Race, sprint and qualifying of a weekend, whichever have results.
    static func sessions(_ race: Race) async throws -> [Session] {
        let age: TimeInterval = race.resultsAge
        let base = "\(race.season)/\(race.round)"
        async let raceData = get("\(base)/results.json?limit=40", maxAge: age, notBefore: race.resultsSettled)
        async let sprintData = get("\(base)/sprint.json?limit=40", maxAge: age, notBefore: race.resultsSettled)
        async let qualifyingData = get("\(base)/qualifying.json?limit=40", maxAge: age, notBefore: race.resultsSettled)
        var out: [Session] = []
        if let d = try? await raceData {
            let rows = resultRows(d["MRData"]["RaceTable"]["Races"][0]["Results"].array, timed: true)
            if !rows.isEmpty { out.append(Session(name: "Race", rows: rows)) }
        }
        if let d = try? await sprintData {
            let rows = resultRows(d["MRData"]["RaceTable"]["Races"][0]["SprintResults"].array, timed: true)
            if !rows.isEmpty { out.append(Session(name: "Sprint", rows: rows)) }
        }
        if let d = try? await qualifyingData {
            let rows = resultRows(d["MRData"]["RaceTable"]["Races"][0]["QualifyingResults"].array, timed: false)
            if !rows.isEmpty { out.append(Session(name: "Qualifying", rows: rows)) }
        }
        return out
    }

    /// The podium of a finished race.
    static func podium(_ race: Race) async -> [Row] {
        let list = (try? await sessions(race)) ?? []
        return Array(list.first { $0.name == "Race" }?.rows.prefix(3) ?? [])
    }

    // MARK: Standings

    private static func standingsList(_ file: String) async throws -> J {
        let list = try await get("current/\(file)", maxAge: 1800)["MRData"]["StandingsTable"]["StandingsLists"][0]
        if !list["season"].str.isEmpty { return list }
        return try await get("\(lastSeason)/\(file)", maxAge: 3600)["MRData"]["StandingsTable"]["StandingsLists"][0]
    }

    static func driverStandings() async throws -> [Standing] {
        let list = try await standingsList("driverStandings.json?limit=100")
        return list["DriverStandings"].array.map { s in
            let team = s["Constructors"][0]
            var out = Standing(id: s["Driver"]["driverId"].str, position: s["position"].str, name: driverName(s["Driver"]),
                               team: team["name"].str, points: s["points"].str, wins: s["wins"].str)
            out.season = list["season"].str
            out.driver = driverRef(s["Driver"], team: team)
            out.teamRef = teamRef(team)
            return out
        }
    }

    static func constructorStandings() async throws -> [Standing] {
        let list = try await standingsList("constructorStandings.json?limit=100")
        return list["ConstructorStandings"].array.map { s in
            var out = Standing(id: s["Constructor"]["constructorId"].str, position: s["position"].str, name: s["Constructor"]["name"].str,
                               team: "", points: s["points"].str, wins: s["wins"].str)
            out.season = list["season"].str
            out.teamRef = teamRef(s["Constructor"])
            return out
        }
    }

    /// Both tables at once (the Rankings card).
    static func rankings() async throws -> Rankings {
        async let drivers = driverStandings()
        async let teams = constructorStandings()
        let d = try await drivers
        let t = (try? await teams) ?? []
        return Rankings(season: d.first?.season ?? "", drivers: d, teams: t)
    }

    // MARK: Profiles

    private static func raceLines(_ d: J) -> [RaceLine] {
        d["MRData"]["RaceTable"]["Races"].array.compactMap { r in
            guard let race = parseRace(r), let res = r["Results"].array.first, let pos = res["positionText"].string else { return nil }
            return RaceLine(race: race, grid: res["grid"].str, position: pos, points: res["points"].str,
                            status: res["status"].str, time: res["Time"]["time"].str, fastest: res["FastestLap"]["rank"].str == "1")
        }.sorted { $0.race.date < $1.race.date }
    }

    static func driverProfile(_ ref: DriverRef) async throws -> DriverProfile {
        let table = (try? await driverStandings()) ?? []
        let standing = table.first { $0.id == ref.id }
        // The results of the same season as the standings.
        let season = table.first?.season ?? "current"
        async let results = getRetrying("\(season)/drivers/\(ref.id)/results.json?limit=100", maxAge: 1800)
        // Started after the results: Jolpica limits the request rate.
        async let history = recentSeasons(driver: ref.id)
        async let about = Wiki.summary(ref.wiki)
        let lines = ((try? await results).map(raceLines)) ?? []
        let seasons = await history
        return DriverProfile(standing: standing, results: lines, seasons: seasons, about: (await about)?.extract)
    }

    static func teamProfile(_ ref: TeamRef) async throws -> TeamProfile {
        let table = (try? await constructorStandings()) ?? []
        let standing = table.first { $0.id == ref.id }
        let season = table.first?.season ?? "current"
        async let results = getRetrying("\(season)/constructors/\(ref.id)/results.json?limit=100", maxAge: 1800)
        // Started after the results: Jolpica limits the request rate.
        async let history = recentSeasons(team: ref.id)
        async let about = Wiki.summary(ref.wiki)
        let drivers = ((try? await driverStandings()) ?? []).filter { $0.driver?.teamId == ref.id }
        let races = ((try? await results)?["MRData"]["RaceTable"]["Races"].array ?? []).compactMap { r -> TeamRaceLine? in
            guard let race = parseRace(r) else { return nil }
            return TeamRaceLine(race: race, entries: resultRows(r["Results"].array, timed: true))
        }.sorted { $0.race.date < $1.race.date }
        let seasons = await history
        return TeamProfile(standing: standing, drivers: drivers, results: races, seasons: seasons, about: (await about)?.extract)
    }

    // MARK: Status

    static func status() async -> String? {
        guard let list = try? await races() else { return nil }
        let cal = Calendar.current
        if list.contains(where: { cal.isDateInToday($0.date) }) { return "Race day" }
        if let next = list.first(where: { $0.date > Date() }) { return "Next: \(Fmt.day(next.date))" }
        return "Off Season"
    }

    // MARK: Looks

    /// Team colour (hex) from the constructor id or name.
    static func color(teamId: String, name: String) -> String {
        let key = (teamId + " " + name).lowercased()
        let table: [(String, String)] = [
            ("mercedes", "27F4D2"), ("ferrari", "E80020"), ("mclaren", "FF8000"), ("red_bull", "3671C6"), ("red bull", "3671C6"),
            ("aston", "229971"), ("alpine", "FF87BC"), ("williams", "64C4FF"), ("racing bulls", "6692FF"), ("rb", "6692FF"),
            ("audi", "F50537"), ("sauber", "52E252"), ("haas", "B6BABD"), ("cadillac", "9AA0A6"),
        ]
        return table.first { key.contains($0.0) }?.1 ?? "8E8E93"
    }

    private static let flagCodes: [String: String] = [
        "british": "GB", "dutch": "NL", "monegasque": "MC", "spanish": "ES", "italian": "IT", "german": "DE", "french": "FR",
        "australian": "AU", "canadian": "CA", "thai": "TH", "japanese": "JP", "finnish": "FI", "mexican": "MX", "danish": "DK",
        "chinese": "CN", "american": "US", "argentine": "AR", "argentinian": "AR", "brazilian": "BR", "new zealander": "NZ",
        "austrian": "AT", "swiss": "CH", "belgian": "BE", "swedish": "SE", "polish": "PL", "russian": "RU", "hungarian": "HU",
        "indonesian": "ID", "venezuelan": "VE", "portuguese": "PT", "irish": "IE", "south african": "ZA", "colombian": "CO",
        "czech": "CZ", "estonian": "EE", "malaysian": "MY", "indian": "IN", "uruguayan": "UY", "chilean": "CL", "liechtensteiner": "LI",
    ]

    /// Flag emoji for a nationality ("Italian" → 🇮🇹); empty when unknown.
    static func flag(_ nationality: String) -> String {
        guard let code = flagCodes[nationality.lowercased()] else { return "" }
        let scalars = code.unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) }
        return String(scalars.map { Character($0) })
    }

    // Wikipedia pictures and logos, looked up once.
    private static let photos = LockedCache<String, URL>()
    private static let logos = LockedCache<String, URL>()

    /// Driver photo: the picture of his English Wikipedia article.
    static func photo(wiki: String) async -> URL? {
        guard !wiki.isEmpty else { return nil }
        if let u = photos[wiki] { return u }
        guard let u = await Wiki.summary(wiki)?.image else { return nil }
        photos[wiki] = u
        return u
    }

    /// Wikipedia articles whose infobox has the team's logo, best first.
    private static let logoTitles: [String: [String]] = [
        "mercedes": ["Mercedes-AMG Petronas F1 Team", "Mercedes-Benz in Formula One"],
        "ferrari": ["Scuderia Ferrari"],
        "mclaren": ["McLaren Racing", "McLaren"],
        "red_bull": ["Red Bull Racing"],
        "aston_martin": ["Aston Martin in Formula One", "Aston Martin Aramco F1 Team", "Aston Martin F1 Team"],
        "alpine": ["Alpine F1 Team"],
        "williams": ["Williams Racing"],
        "rb": ["Racing Bulls", "RB Formula One Team", "Visa Cash App RB"],
        "audi": ["Audi in Formula One", "Audi F1 Team"],
        "sauber": ["Sauber Motorsport", "Stake F1 Team Kick Sauber"],
        "haas": ["Haas F1 Team"],
        "cadillac": ["Cadillac Formula 1 Team", "Cadillac in Formula One", "Cadillac F1 Team"],
    ]

    /// Team logo as a `wikilogo:` URL the image cache resolves (first article that has one).
    static func logo(teamId: String, wiki: String) async -> URL? {
        if let u = logos[teamId] { return u }
        var titles = logoTitles[teamId] ?? []
        if !wiki.isEmpty { titles.append(wiki) }
        for t in titles {
            guard let u = WikiLogo.url(for: t), await WikiLogo.resolve(u) != nil else { continue }
            logos[teamId] = u
            return u
        }
        return nil
    }
}
