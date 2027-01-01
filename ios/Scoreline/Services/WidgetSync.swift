import Foundation
import WidgetKit

/// Tells the Home / Lock Screen widgets which teams the user follows (through the App Group).
enum WidgetSync {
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
        WidgetCenter.shared.reloadAllTimelines()
    }
}
