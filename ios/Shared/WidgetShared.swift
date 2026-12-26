import Foundation

/// A followed team, written by the app into the App Group so the widgets know what to show.
struct WidgetFavorite: Codable, Hashable {
    let leagueId: String
    /// ESPN path ("soccer/ger.1"); nil for leagues the app has to load itself (3. Liga, BBL).
    let espn: String?
    let teamId: String
    let name: String
    let abbr: String
    let logoFile: String?
    /// Its other competitions (cups, Europe, tournaments): league id -> ESPN path.
    var also: [String: String]? = nil
    var key: String { "\(leagueId):\(teamId)" }
}

/// One game as the widget shows it (names already in the club's own language).
struct WidgetGameData: Codable, Identifiable, Hashable {
    let id: String
    let leagueId: String
    /// 0 upcoming, 1 live, 2 finished
    let state: Int
    let date: Date
    let status: String
    let leftName: String, rightName: String
    let leftScore: String, rightScore: String
    let leftLogo: String?, rightLogo: String?
    /// Which favourite this game was picked for (`WidgetFavorite.key`).
    var favKey: String = ""
    /// Codes for the smallest watch complications.
    var leftAbbr: String? = nil
    var rightAbbr: String? = nil
    var link: URL? { URL(string: "scoreline://game/\(leagueId)/\(id)") }
}

enum WidgetShare {
    private static func url(_ name: String) -> URL? { SharedStore.directory?.appendingPathComponent(name) }

    static func save(_ list: [WidgetFavorite]) {
        guard let u = url("widget-favorites.json"), let data = try? JSONEncoder().encode(list) else { return }
        try? data.write(to: u, options: .atomic)
    }

    static func load() -> [WidgetFavorite] {
        guard let u = url("widget-favorites.json"), let data = try? Data(contentsOf: u) else { return [] }
        return (try? JSONDecoder().decode([WidgetFavorite].self, from: data)) ?? []
    }

    /// What the widget showed last, for when it can't load anything.
    static func saveLast(_ list: [WidgetGameData]) {
        guard let u = url("widget-last.json"), let data = try? JSONEncoder().encode(list) else { return }
        try? data.write(to: u, options: .atomic)
    }

    static func loadLast() -> [WidgetGameData] {
        guard let u = url("widget-last.json"), let data = try? Data(contentsOf: u) else { return [] }
        return (try? JSONDecoder().decode([WidgetGameData].self, from: data)) ?? []
    }

    /// Games the app loaded for favourites the widget can't fetch itself.
    static func saveGames(_ list: [WidgetGameData]) {
        guard let u = url("widget-games.json"), let data = try? JSONEncoder().encode(list) else { return }
        try? data.write(to: u, options: .atomic)
    }

    static func loadGames() -> [WidgetGameData] {
        guard let u = url("widget-games.json"), let data = try? Data(contentsOf: u) else { return [] }
        return (try? JSONDecoder().decode([WidgetGameData].self, from: data)) ?? []
    }
}
