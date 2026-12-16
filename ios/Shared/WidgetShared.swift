import Foundation

/// A followed team, written by the app into the App Group so the widgets know what to show.
struct WidgetFavorite: Codable, Hashable {
    let leagueId: String
    let espn: String
    let teamId: String
    let name: String
    let abbr: String
    let logoFile: String?
}

enum WidgetShare {
    private static var fileURL: URL? { SharedStore.directory?.appendingPathComponent("widget-favorites.json") }

    static func save(_ list: [WidgetFavorite]) {
        guard let url = fileURL, let data = try? JSONEncoder().encode(list) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func load() -> [WidgetFavorite] {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([WidgetFavorite].self, from: data)) ?? []
    }
}
