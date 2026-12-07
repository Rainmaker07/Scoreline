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
}
