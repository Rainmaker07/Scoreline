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
        /// Publisher of a web-feed article ("BBC Sport"); empty for ESPN.
        var source: String = ""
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
        guard let path = league.espn else { return [] }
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

    // MARK: Web feeds (leagues ESPN has no news for)

    /// One RSS feed; `keywords` keep only items that mention one of them (empty = everything).
    struct Feed {
        let source: String
        let url: String
        var keywords: [String] = []
    }

    /// English feeds first; the fallback (German) is added only when the English ones give fewer than 3 items.
    struct FeedSet {
        var english: [Feed] = []
        var fallback: [Feed] = []
        var fallbackLanguage = "German"
    }

    static let feedSets: [String: FeedSet] = [
        "atp": FeedSet(english: [Feed(source: "BBC Sport", url: "https://feeds.bbci.co.uk/sport/tennis/rss.xml"),
                                 Feed(source: "The Guardian", url: "https://www.theguardian.com/sport/tennis/rss")]),
        "cycling": FeedSet(english: [Feed(source: "BBC Sport", url: "https://feeds.bbci.co.uk/sport/cycling/rss.xml"),
                                     Feed(source: "The Guardian", url: "https://www.theguardian.com/sport/cycling/rss"),
                                     Feed(source: "VeloNews", url: "https://velo.outsideonline.com/feed/")]),
        "biathlon": FeedSet(english: [Feed(source: "BBC Sport", url: "https://feeds.bbci.co.uk/sport/winter-sports/rss.xml", keywords: ["biathl"])],
                            fallback: [Feed(source: "Sportschau", url: "https://www.sportschau.de/wintersport/biathlon/index~rss2.xml")]),
        "bl3": FeedSet(fallback: [Feed(source: "kicker", url: "https://newsfeed.kicker.de/news/3-liga")]),
        "bbl": FeedSet(fallback: [Feed(source: "Sportschau", url: "https://www.sportschau.de/basketball/index~rss2.xml",
                                       keywords: ["BBL", "Basketball-Bundesliga", "Alba", "Bayern München", "Ulm", "Bamberg", "Würzburg", "Chemnitz",
                                                  "Ludwigsburg", "Oldenburg", "Bonn", "Göttingen", "Towers", "Heidelberg", "Vechta", "Rostock",
                                                  "Trier", "Braunschweig", "Skyliners", "Telekom Baskets", "Rasta"])]),
    ]

    /// Whether the News tab has any source for the league.
    static func hasNews(_ league: League) -> Bool { league.espn != nil || feedSets[league.id] != nil }

    /// "German" when the league's news is not in English.
    static func languageNote(_ league: League) -> String? {
        guard let set = feedSets[league.id], set.english.isEmpty else { return nil }
        return league.espn == nil ? set.fallbackLanguage : nil
    }

    /// Web-feed articles of a league, newest first.
    static func webArticles(_ league: League, limit: Int = 15) async -> [Article] {
        guard let set = feedSets[league.id] else { return [] }
        var items = await loadFeeds(set.english)
        if items.count < 3 { items += await loadFeeds(set.fallback) }
        return Array(items.sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }.prefix(limit))
    }

    /// ESPN news plus web feeds for one league.
    static func leagueNews(_ league: League, limit: Int) async -> [Article] {
        var items: [Article] = []
        if league.espn != nil { items += (try? await articles(league, limit: limit)) ?? [] }
        items += await webArticles(league, limit: limit)
        for i in items.indices { items[i].leagueId = league.id }
        return items
    }

    private static func loadFeeds(_ feeds: [Feed]) async -> [Article] {
        await withTaskGroup(of: [Article].self) { group in
            for f in feeds { group.addTask { await News.fetchFeed(f) } }
            var out: [Article] = []
            for await items in group { out += items }
            return out
        }
    }

    private static func fetchFeed(_ f: Feed) async -> [Article] {
        guard let url = URL(string: f.url), let data = try? await HTTP.shared.data(url, maxAge: 900) else { return [] }
        let parser = RSSParser()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        xml.parse()
        var out: [Article] = []
        for item in parser.items where !item.title.isEmpty {
            let haystack = (item.title + " " + item.desc).lowercased()
            if !f.keywords.isEmpty && !f.keywords.contains(where: { haystack.contains($0.lowercased()) }) { continue }
            var a = Article(id: item.guid.isEmpty ? item.link : item.guid, headline: item.title, summary: nil,
                            image: item.image, url: URL(string: item.link), published: parseDate(item.date), isVideo: false)
            a.source = f.source
            out.append(a)
        }
        return out
    }

    private static let dateFormats: [DateFormatter] = ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "dd MMM yyyy HH:mm:ss Z"].map {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = $0
        return f
    }

    private static func parseDate(_ s: String) -> Date? {
        if s.isEmpty { return nil }
        for f in dateFormats { if let d = f.date(from: s) { return d } }
        return ISO8601DateFormatter().date(from: s)
    }

    /// Minimal RSS / Atom reader: title, link, description, date, guid and the first picture of each item.
    private final class RSSParser: NSObject, XMLParserDelegate {
        struct Item { var title = "", link = "", desc = "", date = "", guid = ""; var image: URL? }
        var items: [Item] = []
        private var cur: Item?
        private var text = ""

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes a: [String: String] = [:]) {
            if name == "item" || name == "entry" { cur = Item() }
            text = ""
            guard cur != nil else { return }
            if name == "media:thumbnail" || name == "media:content" || name == "enclosure", cur?.image == nil, let u = a["url"] {
                let kind = a["medium"] ?? a["type"] ?? "image"
                if kind.hasPrefix("image") { cur?.image = URL(string: u) }
            }
            if name == "link", let h = a["href"], cur?.link.isEmpty == true { cur?.link = h }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) { text += String(decoding: CDATABlock, as: UTF8.self) }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            guard var item = cur else { return }
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch name {
            case "title": if item.title.isEmpty { item.title = t }
            case "link": if item.link.isEmpty { item.link = t }
            case "description", "summary": if item.desc.isEmpty { item.desc = t.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression) }
            case "pubDate", "published", "updated", "dc:date": if item.date.isEmpty { item.date = t }
            case "guid", "id": if item.guid.isEmpty { item.guid = t }
            case "item", "entry":
                items.append(item)
                cur = nil
                text = ""
                return
            default: break
            }
            cur = item
            text = ""
        }
    }

    /// Latest news of several leagues merged, newest first (the News tab).
    static func feed(_ leagues: [League], perLeague: Int = 8) async -> [Article] {
        let list = leagues.filter { hasNews($0) }
        let all: [[Article]] = await withTaskGroup(of: [Article].self) { group in
            for l in list {
                group.addTask { await News.leagueNews(l, limit: perLeague) }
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
