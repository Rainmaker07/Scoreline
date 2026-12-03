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
    }

    struct Video: Identifiable, Hashable {
        let id: String
        let title: String
        let thumbnail: URL?
        let stream: URL?
        let seconds: Int?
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

    /// Highlight clips of a game (ESPN summary "videos"; mostly NBA and MLB).
    static func videos(_ summary: J) -> [Video] {
        summary["videos"].array.compactMap { v in
            let src = v["links"]["source"]
            let stream = src["HLS"]["href"].url ?? src["HD"]["href"].url ?? src["href"].url
            guard stream != nil else { return nil }
            return Video(id: v["id"].str, title: v["headline"].str, thumbnail: v["thumbnail"].url,
                         stream: stream, seconds: v["duration"].int)
        }
    }
}
