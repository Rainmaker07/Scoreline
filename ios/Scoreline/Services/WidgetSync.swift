import Foundation
import WidgetKit

/// Tells the Home / Lock Screen widgets which teams the user follows (through the App Group).
enum WidgetSync {
    @MainActor static func refresh() async {
        let favs = AppStore.shared.favorites.filter { $0.kind == .team }
        var list: [WidgetFavorite] = []
        for f in favs {
            guard let l = f.league, let path = l.espn else { continue }
            let file = await AlertEngine.shareLogo(f.logo)
            list.append(WidgetFavorite(leagueId: l.id, espn: path, teamId: f.entityId, name: f.name, abbr: f.abbr, logoFile: file))
        }
        WidgetShare.save(list)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
