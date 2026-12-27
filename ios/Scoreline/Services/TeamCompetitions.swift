import Foundation

/// The competitions a followed team plays in (league, cups, Europe or national-team tournaments),
/// so alerts and the widget cover all of them. Looked up from its schedules, twice a day.
enum TeamCompetitions {
    private struct Entry: Codable { var leagues: [String]; var at: Date }
    private static let key = "teamCompetitions"

    private static var saved: [String: Entry] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
    }

    /// Looks everything up again (after leagues were removed or added back).
    static func forget() { UserDefaults.standard.removeObject(forKey: key) }

    /// The league ids to watch for this favourite: what was found last, at least its own league.
    static func leagues(of f: Favorite) -> [String] {
        var out = saved[f.id]?.leagues ?? []
        if !out.contains(f.leagueId) { out.insert(f.leagueId, at: 0) }
        return out
    }

    /// Looks up the teams that are due; true when something changed.
    @discardableResult
    static func update(_ favorites: [Favorite]) async -> Bool {
        var all = saved
        var changed = false
        let removed = League.removed
        for f in favorites where f.kind == .team && !removed.contains(f.leagueId) {
            guard let league = f.league, league.provider == .espn, league.family == .soccer else { continue }
            if let old = all[f.id], Date().timeIntervalSince(old.at) < 12 * 3600 { continue }
            let found = await league.source.teamGames(league, id: f.entityId)
            // Nothing loaded (offline): keep what was there and try again next time.
            guard !found.games.isEmpty else { continue }
            let ids = found.competitions.map(\.id)
            if all[f.id]?.leagues != ids { changed = true }
            all[f.id] = Entry(leagues: ids, at: Date())
        }
        all = all.filter { entry in favorites.contains { $0.id == entry.key } }
        if let data = try? JSONEncoder().encode(all) { UserDefaults.standard.set(data, forKey: key) }
        return changed
    }
}
