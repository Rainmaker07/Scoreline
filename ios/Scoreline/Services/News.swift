import Foundation

/// ESPN news (league and team) and game highlight videos.
enum News {
    struct Article: Identifiable, Hashable {
        let id: String
        let headline: String
        let summary: String?
        let image: URL?
        let url: URL?
        let published: Date?
        let isVideo: Bool
        var leagueId: String = ""
    }

    struct Video: Identifiable, Hashable {
        let id: String
        let title: String
        let thumbnail: URL?
        let stream: URL?
        let seconds: Int?
        /// Text ESPN puts on the clip (headline, description, tags), lower case.
        var label: String = ""
        /// The game recap, as opposed to player highlights and other clips. ESPN titles it
        /// "<Team> vs. <Team>: Game Highlights" (the checks show the real clip titles).
        var isRecap: Bool { label.contains("recap") || label.contains("game highlights") }
    }

    static func articles(_ league: League, teamId: String? = nil, limit: Int = 12) async throws -> [Article] {
        guard league.provider == .espn, let path = league.espn else { return [] }
        let team = teamId.map { "&team=\($0)" } ?? ""
        guard let url = URL(string: "\(ESPN.site)/\(path)/news?limit=\(limit)\(team)") else { return [] }
        let d = try await HTTP.shared.json(url, maxAge: 900)
        return d["articles"].array.compactMap { a in
            guard let headline = a["headline"].string else { return nil }
            return Article(id: a["id"].str.isEmpty ? headline : a["id"].str, headline: headline,
                           summary: a["description"].string, image: a["images"][0]["url"].url,
                           url: a["links"]["web"]["href"].url ?? a["links"]["mobile"]["href"].url,
                           published: ESPNDate.parse(a["published"].string),
                           isVideo: a["type"].str.lowercased().contains("media") || a["type"].str.lowercased().contains("video"))
        }
    }

    /// Latest news of several leagues merged, newest first (the News tab).
    static func feed(_ leagues: [League], perLeague: Int = 8) async -> [Article] {
        let list = leagues.filter { $0.provider == .espn && $0.espn != nil }
        let all: [[Article]] = await withTaskGroup(of: [Article].self) { group in
            for l in list {
                group.addTask {
                    var items = (try? await articles(l, limit: perLeague)) ?? []
                    for i in items.indices { items[i].leagueId = l.id }
                    return items
                }
            }
            var out: [[Article]] = []
            for await items in group { out.append(items) }
            return out
        }
        var seen = Set<String>()
        // The same story often appears in several leagues: keep the first copy.
        return all.flatMap { $0 }
            .sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }
            .filter { seen.insert($0.url?.absoluteString ?? $0.headline).inserted }
    }

    /// Video clips of a game (ESPN summary "videos"; mostly NBA and MLB), every clip.
    static func allVideos(_ summary: J) -> [Video] {
        summary["videos"].array.compactMap { v in
            let src = v["links"]["source"]
            let stream = src["HLS"]["href"].url ?? src["HD"]["href"].url ?? src["href"].url
            guard stream != nil else { return nil }
            var parts = [v["headline"].str, v["title"].str, v["description"].str, v["tracking"]["name"].str, v["tracking"]["trackingName"].str]
            parts += v["categories"].array.map { $0["description"].str }
            return Video(id: v["id"].str, title: v["headline"].str, thumbnail: v["thumbnail"].url,
                         stream: stream, seconds: v["duration"].int, label: parts.joined(separator: " ").lowercased())
        }
    }

    /// Game recaps only: no player highlights or other clips.
    static func videos(_ summary: J) -> [Video] { allVideos(summary).filter(\.isRecap) }
}
