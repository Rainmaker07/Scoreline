import Foundation

/// Biathlon: the World Cup season from Wikipedia's season article (calendar, results, standings).
///
/// There is no live data: the IBU's results service (biathlonresults.com) answers the app with
/// HTTP 401 and an empty body (checked in CI, 1.8.1), so it isn't used.
enum Biathlon {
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

    static var wikiTitle: String { "\(seasonLabel.prefix(4))–\(seasonLabel.suffix(2)) Biathlon World Cup" }

    static func wikiSections() async throws -> [WikiSectionTables] {
        try await WikiEvents.sections(wikiTitle, finished: false)
    }

    /// The league switcher has no status line for biathlon.
    static func status() async -> String? { nil }
}
