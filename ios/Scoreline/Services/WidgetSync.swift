import Foundation
import WidgetKit

/// Tells the Home / Lock Screen widgets which teams the user follows (through the App Group) and,
/// for leagues the widget can't fetch itself (3. Liga, BBL), hands over the games the app loaded.
enum WidgetSync {
    private static var lastGames = Date.distantPast

    @MainActor static func refresh() async {
        let removed = AppStore.shared.hiddenLeagues
        let favs = AppStore.shared.favorites.filter { $0.kind == .team && !removed.contains($0.leagueId) }
        await TeamCompetitions.update(favs)
        var list: [WidgetFavorite] = []
        for f in favs {
            guard let l = f.league, l.isTeamSport else { continue }
            let file = await AlertEngine.shareLogo(f.logo)
            var also: [String: String] = [:]
            for id in TeamCompetitions.leagues(of: f) where id != l.id && !removed.contains(id) { if let path = League.byId(id)?.espn { also[id] = path } }
            list.append(WidgetFavorite(leagueId: l.id, espn: l.provider == .espn ? l.espn : nil, teamId: f.entityId, name: f.name, abbr: f.abbr, logoFile: file,
                                       also: also.isEmpty ? nil : also))
        }
        WidgetShare.save(list)
        await refreshGames(force: true, reload: false)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Loads the games of followed teams in non-ESPN leagues (at most every 5 minutes unless forced).
    @MainActor static func refreshGames(force: Bool = false, reload: Bool = true) async {
        guard force || Date().timeIntervalSince(lastGames) > 300 else { return }
        lastGames = Date()
        let favs = WidgetShare.load().filter { $0.espn == nil }
        let saved = WidgetShare.loadGames()
        if favs.isEmpty && saved.isEmpty { return }
        var out: [WidgetGameData] = []
        var cache: [String: [Game]] = [:]
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        for f in favs {
            guard let league = League.byId(f.leagueId) else { continue }
            if cache[league.id] == nil {
                if league.source.wholeSchedule {
                    cache[league.id] = try? await league.source.schedule(league)
                } else {
                    let days = (-1...6).compactMap { cal.date(byAdding: .day, value: $0, to: today) }
                    cache[league.id] = try? await GameFeed.days(league, days)
                }
            }
            // Couldn't be loaded: what the widget has now stays.
            guard let all = cache[league.id] else { out += saved.filter { $0.favKey == f.key }; continue }
            let mine = all.filter { $0.home.id == f.teamId || $0.away.id == f.teamId }
            let live = mine.filter { $0.state == .live }
            let next = mine.filter { $0.state == .pre && !$0.isCalledOff && $0.date > Date().addingTimeInterval(-3 * 3600) }.sorted { $0.date < $1.date }
            let done = mine.filter { $0.state == .post }.sorted { $0.date > $1.date }
            guard let g = live.first ?? next.first ?? done.first else { continue }
            let l = g.ordered.left, r = g.ordered.right
            let state = g.state == .live ? 1 : g.state == .pre ? 0 : 2
            var status = g.statusText
            if state == 0 {
                status = cal.isDateInToday(g.date) ? Fmt.time(g.date) : "\(Fmt.day(g.date)) \(Fmt.time(g.date))"
            } else if state == 2 {
                status = "Final"
            }
            out.append(WidgetGameData(
                id: g.id, leagueId: g.leagueId, state: state, date: g.date, status: status,
                leftName: l.short, rightName: r.short,
                leftScore: state == 0 ? "" : (l.score ?? "0"), rightScore: state == 0 ? "" : (r.score ?? "0"),
                leftLogo: await AlertEngine.shareLogo(l.logo), rightLogo: await AlertEngine.shareLogo(r.logo),
                favKey: f.key))
        }
        guard out != saved else { return }
        WidgetShare.saveGames(out)
        if reload { WidgetCenter.shared.reloadAllTimelines() }
    }
}
