import Foundation

/// Finds a player photo: the given headshot if it loads, else the Wikipedia lead image. Results are remembered per player.
enum PlayerPhotos {
    private static let cache = LookupCache()

    static func best(primary: URL?, name: String, team: String) async -> URL? {
        let key = "\(name)|\(team)"
        if let hit = cache[key] { return hit }
        var url: URL?
        if let primary, await ImageStore.shared.image(primary) != nil {
            url = primary
        }
        if url == nil, let s = await Wiki.summary(name),
           let d = s.description?.lowercased(),
           ["football", "soccer", "basketball", "baseball", "rugby", "tennis", "cyclist", "player"].contains(where: { d.contains($0) }) {
            url = s.image
        }
        cache[key] = url
        return url
    }
}
