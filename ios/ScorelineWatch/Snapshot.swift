import Foundation

/// Games as the watch app hands them to the complications (both targets use this file).
enum Snapshot {
    static func make(_ g: Game, leftLogo: String? = nil, rightLogo: String? = nil) -> WidgetGameData {
        let l = g.ordered.left, r = g.ordered.right
        let state = g.state == .live ? 1 : g.state == .pre ? 0 : 2
        return WidgetGameData(
            id: g.id, leagueId: g.leagueId, state: state, date: g.date,
            status: state == 0 ? (g.isCalledOff ? g.statusText : "") : state == 2 ? "Final" : g.statusText,
            leftName: l.short, rightName: r.short,
            leftScore: state == 0 ? "" : (l.score ?? "0"), rightScore: state == 0 ? "" : (r.score ?? "0"),
            leftLogo: leftLogo, rightLogo: rightLogo, favKey: "",
            leftAbbr: l.abbr, rightAbbr: r.abbr)
    }

    /// The game worth showing now: live, just finished, next, else the last result.
    static func pick(_ games: [WidgetGameData], now: Date = Date()) -> WidgetGameData? {
        if let live = games.first(where: { isOn($0, now) }) { return live }
        let done = games.filter { $0.state == 2 }.sorted { $0.date > $1.date }
        if let recent = done.first, now.timeIntervalSince(recent.date) < 8 * 3600 { return recent }
        let next = games.filter { $0.state == 0 && $0.date > now && $0.status.isEmpty }.sorted { $0.date < $1.date }
        return next.first ?? done.first ?? games.first
    }

    /// Being played, as far as the watch knows.
    static func isOn(_ g: WidgetGameData, _ now: Date) -> Bool {
        let since = now.timeIntervalSince(g.date)
        return g.state != 2 && g.status != "Postponed" && g.status != "Canceled" && (g.state == 1 || since >= 0) && since < 5 * 3600
    }

    /// The same game with the current score.
    static func update(_ old: WidgetGameData) async -> WidgetGameData? {
        guard let league = League.byId(old.leagueId), let g = await find(league, id: old.id, date: old.date) else { return nil }
        return make(g, leftLogo: old.leftLogo, rightLogo: old.rightLogo)
    }

    /// A game from its day's scoreboard (ESPN files late games under the US date, so the day before counts too).
    static func find(_ league: League, id: String, date: Date) async -> Game? {
        if league.source.wholeSchedule { return try? await league.source.schedule(league).first { $0.id == id } }
        let cal = Calendar.current
        let day = cal.startOfDay(for: date)
        for offset in [0, -1] {
            guard let d = cal.date(byAdding: .day, value: offset, to: day) else { continue }
            if let g = try? await league.source.scoreboard(league, date: d).first(where: { $0.id == id }) { return g }
        }
        return nil
    }

    /// "20:30" today, "Sa., 24. Dez. 20:30" otherwise.
    static func when(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? Fmt.time(date) : "\(Fmt.day(date)) \(Fmt.time(date))"
    }
}
