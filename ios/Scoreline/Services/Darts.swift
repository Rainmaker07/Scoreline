import Foundation

/// PDC darts from Wikipedia: the latest edition of each major event (draw, results) and the
/// Order of Merit. There is no free live darts API, so nothing here is live.
enum Darts {
    struct Event: Identifiable, Hashable {
        var id: String { title }
        let name: String
        /// Wikipedia article.
        let title: String
        let sections: [WikiSectionTables]
        static func == (a: Event, b: Event) -> Bool { a.title == b.title }
        func hash(into h: inout Hasher) { h.combine(title) }
    }

    /// (name, article titles to try; "%Y" is the year, newest edition first).
    private static let series: [(String, [String])] = [
        ("World Championship", ["%Y PDC World Darts Championship"]),
        ("Premier League", ["%Y Premier League Darts"]),
        ("Masters", ["%Y Masters (darts)"]),
        ("UK Open", ["%Y UK Open (darts)"]),
        ("World Matchplay", ["%Y World Matchplay (darts)", "%Y World Matchplay"]),
        ("World Series Finals", ["%Y World Series of Darts Finals"]),
        ("World Grand Prix", ["%Y World Grand Prix (darts)"]),
        ("European Championship", ["%Y European Championship (darts)"]),
        ("Grand Slam of Darts", ["%Y Grand Slam of Darts"]),
        ("Players Championship Finals", ["%Y Players Championship Finals"]),
        ("World Cup of Darts", ["%Y PDC World Cup of Darts"]),
    ]

    private static func load(_ name: String, templates: [String]) async -> Event? {
        let y = Calendar.current.component(.year, from: Date())
        // The World Championship starts in December: next year's edition is already the current one.
        for year in [y + 1, y, y - 1] {
            for t in templates {
                let title = t.replacingOccurrences(of: "%Y", with: String(year))
                if let s = try? await WikiEvents.sections(title, finished: false),
                   s.contains(where: { !$0.tables.isEmpty || !$0.results.isEmpty }) {
                    return Event(name: name, title: title, sections: s)
                }
            }
        }
        return nil
    }

    /// Events whose latest article has tables, in the order above.
    static func events() async throws -> [Event] {
        let found: [(Int, Event)] = await withTaskGroup(of: (Int, Event?).self) { group in
            for (i, s) in series.enumerated() {
                group.addTask { (i, await load(s.0, templates: s.1)) }
            }
            var out: [(Int, Event)] = []
            for await (i, e) in group { if let e { out.append((i, e)) } }
            return out
        }
        let list = found.sorted { $0.0 < $1.0 }.map(\.1)
        guard !list.isEmpty else { throw FetchError.parse("No darts articles") }
        return list
    }

    /// PDC Order of Merit (the ranking article).
    static func rankings() async -> Event? {
        guard let s = try? await WikiEvents.sections("PDC Order of Merit", finished: false),
              s.contains(where: { !$0.tables.isEmpty }) else { return nil }
        return Event(name: "Order of Merit", title: "PDC Order of Merit", sections: s)
    }

    // MARK: Players

    struct RankRow: Identifiable, Hashable {
        var id: String { name }
        let rank: String
        let name: String
        let value: String
        /// Column heading of the value ("Prize money").
        var valueTitle = ""
        /// Three-letter country code ("ENG") when the source gives one.
        var country = ""
    }

    /// "2027" from "2027 PDC World Darts Championship"; "Current" for undated article titles.
    static func year(_ e: Event) -> String {
        let y = String(e.title.prefix(4))
        return y.allSatisfy(\.isNumber) ? y : "Current"
    }

    /// "3–1" → (3, 1); nil when the cell is not a score yet.
    static func legs(_ s: String) -> (Int, Int)? {
        guard let re = try? NSRegularExpression(pattern: #"(\d+)\s*[–\-]\s*(\d+)"#),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.numberOfRanges == 3,
              let ra = Range(m.range(at: 1), in: s), let rb = Range(m.range(at: 2), in: s),
              let a = Int(s[ra]), let b = Int(s[rb]) else { return nil }
        return (a, b)
    }

    /// "Evening session (19:00 GMT)" → "Evening session (20:00 your time)".
    static func localSession(_ caption: String) -> String {
        guard let re = try? NSRegularExpression(pattern: #"\((\d{1,2}):(\d{2}) (?:GMT|UTC)\)"#),
              let m = re.firstMatch(in: caption, range: NSRange(caption.startIndex..., in: caption)),
              let whole = Range(m.range, in: caption),
              let h = Range(m.range(at: 1), in: caption).flatMap({ Int(caption[$0]) }),
              let mi = Range(m.range(at: 2), in: caption).flatMap({ Int(caption[$0]) }) else { return caption }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        var comps = utc.dateComponents([.year, .month, .day], from: Date())
        comps.hour = h
        comps.minute = mi
        guard let date = utc.date(from: comps) else { return caption }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "HH:mm"
        return caption.replacingCharacters(in: whole, with: "(\(f.string(from: date)) your time)")
    }

    /// Flag emoji for a three-letter country code (England, Scotland, Wales and Northern Ireland get their own flags).
    static func flag(_ code: String) -> String {
        let sub: [String: String] = ["ENG": "gbeng", "SCO": "gbsct", "WAL": "gbwls"]
        if let tag = sub[code.uppercased()] {
            var out = "\u{1F3F4}"
            for ch in tag.unicodeScalars { out.unicodeScalars.append(UnicodeScalar(0xE0000 + ch.value)!) }
            out.unicodeScalars.append(UnicodeScalar(0xE007F)!)
            return out
        }
        let iso: [String: String] = [
            "NED": "NL", "GER": "DE", "BEL": "BE", "AUS": "AU", "AUT": "AT", "CAN": "CA", "DEN": "DK", "ESP": "ES", "FRA": "FR",
            "HKG": "HK", "IRL": "IE", "NIR": "GB", "ITA": "IT", "JPN": "JP", "LAT": "LV", "LTU": "LT", "NZL": "NZ", "POL": "PL",
            "POR": "PT", "RSA": "ZA", "SWE": "SE", "SUI": "CH", "USA": "US", "CZE": "CZ", "HUN": "HU", "FIN": "FI", "NOR": "NO",
            "PHI": "PH", "SGP": "SG", "SIN": "SG", "CHN": "CN", "KOR": "KR", "GRE": "GR", "CRO": "HR", "SLO": "SI", "SVK": "SK",
            "ROU": "RO", "ISR": "IL", "UAE": "AE", "TUR": "TR", "BRA": "BR", "ARG": "AR", "MEX": "MX", "IND": "IN", "THA": "TH",
            "MAS": "MY", "GIB": "GI", "SRB": "RS", "UKR": "UA", "BUL": "BG", "EST": "EE", "LUX": "LU", "GBR": "GB", "TPE": "TW",
            "CYP": "CY", "MLT": "MT", "ISL": "IS", "COL": "CO", "CHI": "CL", "URU": "UY", "ZIM": "ZW", "NAM": "NA", "UGA": "UG",
        ]
        guard let two = iso[code.uppercased()] else { return "🎯" }
        return two.unicodeScalars.compactMap { UnicodeScalar(0x1F1E6 + $0.value - 65) }.map { String($0) }.joined()
    }

    /// One place a player shows up in the loaded events: "UK Open · Round of 32: 6–3 …".
    struct Appearance: Identifiable, Hashable {
        let id: String
        let event: String
        let section: String
        let line: String
    }

    struct Profile {
        let name: String
        let summary: Wiki.Summary?
        let rank: RankRow?
        let appearances: [Appearance]
    }

    /// Words that never belong to a player's name (headers, rounds, countries): such cells are not links.
    private static let notNames: Set<String> = [
        "round", "final", "finals", "winner", "runner-up", "runner", "semi-final", "semi-finals", "semifinals", "quarter-final",
        "quarter-finals", "quarterfinals", "last", "group", "prize", "total", "champion", "bye", "seed", "seeds", "average",
        "match", "matches", "leg", "legs", "set", "sets", "world", "series", "grand", "slam", "premier", "league", "masters", "open",
        "cup", "tour", "darts", "united", "south", "north", "new", "republic", "kingdom", "england", "scotland", "wales", "ireland",
        "germany", "netherlands", "player", "players", "name", "date", "venue", "stage", "position", "points", "money", "qualified",
        "qualifier", "qualifiers", "tbd", "to", "be", "announced", "and", "vs", "v", "pdc", "european", "uk", "order", "merit",
        "rank", "ranking", "finalist", "finalists", "night", "week", "day", "play-offs", "playoffs", "table", "pos", "pld", "pts",
    ]

    /// "Luke Humphries (1)" → "Luke Humphries": seeds, flags notes and footnotes removed.
    static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: #"\([^)]*\)|\[[^\]]*\]"#, with: " ", options: .regularExpression)
        // "Rob Cross 81.73": the match average written after the name.
        t = t.replacingOccurrences(of: #"\s+\d{2,3}\.\d{1,2}\s*$"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "*", with: "").replacingOccurrences(of: "\u{00A0}", with: " ")
        return t.split(separator: " ").joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    /// A table cell that is most likely a player's name (two to four capitalised words, no digits).
    static func looksLikePlayer(_ s: String) -> Bool {
        let n = clean(s)
        guard n.count >= 5, n.count <= 32, n.rangeOfCharacter(from: .decimalDigits) == nil else { return false }
        let words = n.split(separator: " ")
        guard (2...4).contains(words.count) else { return false }
        let small: Set<String> = ["van", "de", "der", "den", "von", "la", "le", "da", "di", "del", "ten"]
        guard words.allSatisfy({ $0.first?.isUppercase == true || small.contains($0.lowercased()) }) else { return false }
        guard !words.contains(where: { notNames.contains($0.lowercased()) }) else { return false }
        let allowed = CharacterSet.letters.union(CharacterSet(charactersIn: " '.-"))
        return n.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    /// Lower-case, accent-free form for comparing names.
    static func key(_ s: String) -> String {
        clean(s).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
    }

    /// "Luke Humphries 6–3 Michael van Gerwen" → (left, score, right).
    static func parseResult(_ s: String) -> (left: String, a: Int, b: Int, right: String)? {
        guard let re = try? NSRegularExpression(pattern: #"^(.+?)\s+(\d+)\s*[–\-]\s*(\d+)\s+(.+)$"#),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.numberOfRanges == 5 else { return nil }
        func part(_ i: Int) -> String { Range(m.range(at: i), in: s).map { String(s[$0]) } ?? "" }
        guard let a = Int(part(2)), let b = Int(part(3)) else { return nil }
        let left = clean(part(1)), right = clean(part(4))
        return left.isEmpty || right.isEmpty ? nil : (left, a, b, right)
    }

    /// The Order of Merit table: rank, player and prize money (or points).
    static func orderOfMerit(_ e: Event) -> [RankRow] {
        for t in e.sections.flatMap(\.tables) {
            guard t.rows.count >= 10, let header = t.rows.first,
                  let nameCol = t.column("player") ?? t.column("name") else { continue }
            let rankCol = [t.column("rank"), t.column("pos"), t.column("#"), t.column("no")].compactMap { $0 }.first { $0 != nameCol } ?? 0
            // Only a table with a prize money / points column is a ranking (not the list of former number ones).
            guard let valueCol = header.indices.last(where: { i in
                i != nameCol && i != rankCol && ["money", "earn", "prize", "£", "point"].contains { header[i].lowercased().contains($0) }
            }) else { continue }
            // The real ranking starts at 1, 2, 3 (not the list of former number ones).
            let firstRanks = t.rows.dropFirst().prefix(2).map { Int($0.indices.contains(rankCol) ? $0[rankCol].filter(\.isNumber) : "") }
            guard firstRanks == [1, 2] else { continue }
            let rows: [RankRow] = t.rows.dropFirst().compactMap { r in
                guard r.count > max(nameCol, rankCol, valueCol) else { return nil }
                let name = clean(r[nameCol])
                guard looksLikePlayer(name) else { return nil }
                return RankRow(rank: r[rankCol], name: name, value: r[valueCol], valueTitle: clean(header[valueCol]))
            }
            if rows.count >= 8 { return rows }
        }
        return []
    }

    /// The current Order of Merit from the World Championship article: its seeds table has one cell
    /// "PDC Order of Merit (Top 32 seeded) Luke Littler (ENG) Gian van Veen (NED) …" in rank order.
    static func currentOrder(_ events: [Event]) async -> [RankRow] {
        guard let wc = events.first(where: { $0.name == "World Championship" }),
              let re = try? NSRegularExpression(pattern: #"([^()]+?)\s+\(([A-Z]{3})\)"#),
              let html = try? await WikiEvents.page(wc.title, finished: false) else { return [] }
        // The seeds table is not in a section the event loader keeps: read the whole article.
        for t in WikiHTML.tables(in: html) {
            for raw in t.rows.flatMap({ $0 }) {
                let cell = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard cell.hasPrefix("PDC Order of Merit") else { continue }
                var rows: [RankRow] = []
                let ns = cell as NSString
                for m in re.matches(in: cell, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges == 3 {
                    let name = clean(ns.substring(with: m.range(at: 1)))
                    let country = ns.substring(with: m.range(at: 2))
                    guard looksLikePlayer(name) else { continue }
                    rows.append(RankRow(rank: "\(rows.count + 1)", name: name, value: country, valueTitle: "Country", country: country))
                }
                if rows.count >= 8 { return rows }
            }
        }
        return []
    }

    private static let photos = LockedCache<String, URL>()

    /// Wikipedia article of a darts player ("Luke Littler"; "(darts player)" when the plain name is another person).
    static func summary(_ name: String) async -> Wiki.Summary? {
        for title in [name, "\(name) (darts player)"] {
            if let s = await Wiki.summary(title),
               ((s.description ?? "") + (s.extract ?? "")).lowercased().contains("dart") { return s }
        }
        return nil
    }

    static func photo(_ name: String) async -> URL? {
        if let u = photos[name] { return u }
        guard let u = await summary(name)?.image else { return nil }
        photos[name] = u
        return u
    }

    /// A player's page: Wikipedia text and picture, ranking and every row of the loaded events that names him.
    static func profile(_ name: String) async -> Profile {
        let sum = await summary(name)
        let loaded = (try? await events()) ?? []
        var rank: RankRow?
        if let top = await currentOrder(loaded).first(where: { key($0.name) == key(name) }) {
            rank = top
        } else if let oom = await rankings() {
            rank = orderOfMerit(oom).first { key($0.name) == key(name) }
        }
        let k = key(name)
        var found: [Appearance] = []
        for e in loaded {
            for sec in e.sections {
                for r in sec.results where key(r).contains(k) {
                    found.append(Appearance(id: "\(e.title)|\(sec.title)|\(found.count)", event: e.name, section: sec.title, line: r))
                }
                for t in sec.tables {
                    for r in t.rows.dropFirst() where r.contains(where: { key($0) == k }) {
                        let cells = r.map { clean($0) }.filter { !$0.isEmpty }
                        found.append(Appearance(id: "\(e.title)|\(sec.title)|\(found.count)", event: e.name, section: sec.title,
                                                line: cells.joined(separator: " · ")))
                    }
                }
            }
        }
        return Profile(name: name, summary: sum, rank: rank, appearances: Array(found.prefix(40)))
    }
}
