import SwiftUI
import UIKit
import WidgetKit

struct FavouritesEntry: TimelineEntry {
    let date: Date
    let games: [WidgetGameData]
    let hasFavorites: Bool
}

private struct ScoreboardResponse: Decodable {
    struct Team: Decodable { let id: String?; let abbreviation: String?; let logo: String?; let displayName: String?; let shortDisplayName: String?; let name: String? }
    struct Competitor: Decodable { let homeAway: String?; let score: String?; let team: Team? }
    struct Competition: Decodable { let competitors: [Competitor]? }
    struct StatusType: Decodable { let state: String?; let shortDetail: String?; let name: String? }
    struct Status: Decodable { let type: StatusType? }
    struct Event: Decodable { let id: String; let date: String?; let status: Status?; let competitions: [Competition]? }
    let events: [Event]?
}

struct FavouritesProvider: TimelineProvider {
    func placeholder(in context: Context) -> FavouritesEntry { FavouritesEntry(date: Date(), games: [], hasFavorites: true) }

    func getSnapshot(in context: Context, completion: @escaping (FavouritesEntry) -> Void) {
        Task { completion(await load()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FavouritesEntry>) -> Void) {
        Task {
            let entry = await load()
            let live = entry.games.contains { $0.state == 1 }
            let soon = entry.games.contains { $0.state == 0 && $0.date.timeIntervalSinceNow < 3600 }
            let next = Date().addingTimeInterval(live || soon ? 5 * 60 : 30 * 60)
            completion(Timeline(entries: [entry], policy: .after(next)))
        }
    }

    private static let isoParser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm'Z'"
        return f
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd"
        return f
    }()

    private static func english(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = format
        return f
    }
    private static let timeFormatter = english("HH:mm")
    private static let dayTimeFormatter = english("E d MMM HH:mm")

    private func load() async -> FavouritesEntry {
        let favs = Array(WidgetShare.load().prefix(12))
        if favs.isEmpty { return FavouritesEntry(date: Date(), games: [], hasFavorites: false) }
        // The leagues of your first teams (not a random pick), at most six to keep the widget quick.
        var ordered: [String] = []
        for p in favs.compactMap(\.espn) where !ordered.contains(p) { ordered.append(p) }
        // Then the cups and European or tournament games of those teams.
        for p in favs.flatMap({ ($0.also ?? [:]).values.sorted() }) where !ordered.contains(p) { ordered.append(p) }
        let paths = ordered.prefix(9)
        // Yesterday to tomorrow first; the days after only for leagues of teams that still have no next game.
        let near = await Self.fetch(paths: Array(paths), days: -1...1)
        var events = near.events
        let waiting = paths.filter { path in
            favs.contains { fav in
                let mine = ([fav.espn].compactMap { $0 }) + Array((fav.also ?? [:]).values)
                return mine.contains(path) && !mine.contains { p in
                    (events[p] ?? []).contains { Self.plays(fav.teamId, in: $0) && $0.status?.type?.state != "post" }
                }
            }
        }
        if !waiting.isEmpty && !events.isEmpty {
            let later = await Self.fetch(paths: Array(waiting), days: 2...5)
            for (path, list) in later.events { events[path, default: []] += list }
        }
        // Offline: what was shown last.
        if near.failed, events.isEmpty {
            let last = WidgetShare.loadLast().filter { g in favs.contains { $0.key == g.favKey } }
            if !last.isEmpty { return FavouritesEntry(date: Date(), games: last, hasFavorites: true) }
        }
        var picked: [(Int, Date, WidgetGameData)] = []
        let snapshot = WidgetShare.loadGames()
        var seen = Set<String>()
        for fav in favs {
            if fav.espn == nil {
                if let g = snapshot.first(where: { $0.favKey == fav.key }), seen.insert(g.leagueId + g.id).inserted {
                    picked.append((g.state == 1 ? 0 : g.state == 0 ? 1 : 2, g.date, g))
                }
                continue
            }
            var parsed: [WidgetGameData] = []
            var sources: [(String, String)] = [(fav.leagueId, fav.espn ?? "")]
            sources += (fav.also ?? [:]).sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
            for (leagueId, path) in sources {
                parsed += (events[path] ?? []).filter { Self.plays(fav.teamId, in: $0) }.compactMap { Self.parse($0, fav: fav, leagueId: leagueId, path: path) }
            }
            let live = parsed.filter { $0.state == 1 }
            let upcoming = parsed.filter { $0.state == 0 }.sorted { $0.date < $1.date }
            let done = parsed.filter { $0.state == 2 }.sorted { $0.date > $1.date }
            guard let g = live.first ?? upcoming.first ?? done.first else { continue }
            if seen.insert(g.leagueId + g.id).inserted {
                picked.append((g.state == 1 ? 0 : g.state == 0 ? 1 : 2, g.date, g))
            }
        }
        picked.sort { (x: (Int, Date, WidgetGameData), y: (Int, Date, WidgetGameData)) -> Bool in
            if x.0 != y.0 { return x.0 < y.0 }
            return x.0 == 2 ? x.1 > y.1 : x.1 < y.1
        }
        let games = Array(picked.prefix(4).map(\.2))
        WidgetShare.saveLast(games)
        return FavouritesEntry(date: Date(), games: games, hasFavorites: true)
    }

    private static func plays(_ teamId: String, in ev: ScoreboardResponse.Event) -> Bool {
        (ev.competitions?.first?.competitors ?? []).contains { $0.team?.id == teamId }
    }

    /// Scoreboards of several leagues and days (counted from today), by league. `failed`: at least one didn't load.
    private static func fetch(paths: [String], days: ClosedRange<Int>) async -> (events: [String: [ScoreboardResponse.Event]], failed: Bool) {
        let dates = days.compactMap { Calendar.current.date(byAdding: .day, value: $0, to: Date()) }
        return await withTaskGroup(of: (String, [ScoreboardResponse.Event]?).self) { group -> (events: [String: [ScoreboardResponse.Event]], failed: Bool) in
            for path in paths {
                for day in dates {
                    group.addTask { (path, await fetch(path: path, day: day)) }
                }
            }
            var events: [String: [ScoreboardResponse.Event]] = [:]
            var failed = false
            for await (path, list) in group {
                if let list { events[path, default: []] += list } else { failed = true }
            }
            return (events, failed)
        }
    }

    /// nil when it couldn't be loaded.
    private static func fetch(path: String, day: Date) async -> [ScoreboardResponse.Event]? {
        let url = URL(string: "https://site.api.espn.com/apis/site/v2/sports/\(path)/scoreboard?dates=\(dayFormatter.string(from: day))")!
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let r = try? JSONDecoder().decode(ScoreboardResponse.self, from: data) else { return nil }
        return r.events ?? []
    }

    private static func parse(_ ev: ScoreboardResponse.Event, fav: WidgetFavorite, leagueId: String, path: String) -> WidgetGameData? {
        guard let comps = ev.competitions?.first?.competitors, comps.count == 2,
              let me = comps.first(where: { $0.team?.id == fav.teamId }),
              let other = comps.first(where: { $0.team?.id != fav.teamId }) else { return nil }
        let state: Int
        let typeName = ev.status?.type?.name ?? ""
        let off = ["POSTPONED", "SUSPENDED", "CANCEL", "ABANDONED"].contains { typeName.contains($0) }
        switch ev.status?.type?.state {
        case "in": state = 1
        case "post": state = 2
        default: state = 0
        }
        // ESPN files a postponed game under "post": it hasn't been played.
        let shown = off ? 0 : state
        let date = ev.date.flatMap { isoParser.date(from: $0) } ?? Date()
        let status: String
        if off {
            status = typeName.contains("CANCEL") || typeName.contains("ABANDONED") ? "Canceled" : "Postponed"
        } else if shown == 0 {
            status = (Calendar.current.isDateInToday(date) ? timeFormatter : dayTimeFormatter).string(from: date)
        } else {
            status = ev.status?.type?.shortDetail ?? (shown == 1 ? "Live" : "Final")
        }
        // The NBA and MLB list the away side first, everyone else the home side.
        let awayFirst = path.hasSuffix("/nba") || path.hasSuffix("/mlb")
        let myHome = me.homeAway == "home"
        let myLeft = awayFirst ? !myHome : myHome
        let myScore = shown == 0 ? "" : (me.score ?? "0")
        let otherScore = shown == 0 ? "" : (other.score ?? "0")
        let myName = ClubNames.fix(name: fav.name, short: fav.name, abbr: fav.abbr).short
        let otherName = clubName(other.team)
        let myLogo = fav.logoFile
        let otherLogo = logo(other.team?.logo)
        return WidgetGameData(
            id: ev.id, leagueId: leagueId, state: shown, date: date, status: status,
            leftName: myLeft ? myName : otherName, rightName: myLeft ? otherName : myName,
            leftScore: myLeft ? myScore : otherScore, rightScore: myLeft ? otherScore : myScore,
            leftLogo: myLeft ? myLogo : otherLogo, rightLogo: myLeft ? otherLogo : myLogo,
            favKey: fav.key)
    }

    /// The club's name in its own language (same rules as the app).
    private static func clubName(_ t: ScoreboardResponse.Team?) -> String {
        let full = t?.displayName ?? t?.name ?? t?.abbreviation ?? "—"
        var short = t?.shortDisplayName ?? t?.name ?? full
        // ESPN shortens some clubs to an initial ("S Bratislava"): use the real name instead.
        if short.range(of: #"^[A-Z]\.? [A-Z]"#, options: .regularExpression) != nil {
            var n = full
            for p in ["1. FC ", "FC ", "AFC ", "SK ", "SC "] where n.hasPrefix(p) { n.removeFirst(p.count) }
            for x in [" FC", " AFC", " F.C."] where n.hasSuffix(x) { n.removeLast(x.count) }
            short = n
        }
        return ClubNames.fix(name: full, short: short, abbr: t?.abbreviation ?? "").short
    }

    /// Opponent logos are cached in the App Group folder after the first download; returns the file name.
    private static func logo(_ urlString: String?) -> String? {
        guard let s = urlString, let url = URL(string: s) else { return nil }
        let name = SharedStore.logoName(for: url)
        if SharedStore.logo(file: name) != nil { return name }
        guard let data = try? Data(contentsOf: url), let img = UIImage(data: data) else { return nil }
        let side: CGFloat = 120
        let scale = min(1, side / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let small = UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        guard let png = small.pngData(), SharedStore.saveLogo(png, name: name) else { return nil }
        return name
    }
}

private struct TeamMark: View {
    let file: String?
    let abbr: String
    let size: CGFloat
    var body: some View {
        if let file, let image = SharedStore.logo(file: file) {
            Image(uiImage: image).resizable().scaledToFit().frame(width: size, height: size)
        } else {
            Text(String(abbr.prefix(3)).uppercased()).font(.system(size: size * 0.4, weight: .heavy)).minimumScaleFactor(0.5)
                .frame(width: size, height: size).background(Circle().fill(.white.opacity(0.15)))
        }
    }
}

private struct GameRow: View {
    let game: WidgetGameData
    var body: some View {
        HStack(spacing: 6) {
            TeamMark(file: game.leftLogo, abbr: game.leftName, size: 26)
            Text(game.leftName).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.5)
            Spacer(minLength: 4)
            VStack(spacing: 0) {
                if game.state == 0 {
                    Text(game.status).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                } else {
                    Text("\(game.leftScore) – \(game.rightScore)").font(.headline.weight(.heavy)).monospacedDigit()
                    Text(game.status).font(.caption2).foregroundStyle(game.state == 1 ? .green : .secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Text(game.rightName).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.5)
            TeamMark(file: game.rightLogo, abbr: game.rightName, size: 26)
        }
        .foregroundStyle(.white)
    }
}

struct FavouritesView: View {
    let entry: FavouritesEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if !entry.hasFavorites {
                message("Follow a team in Scoreline to see its games here.")
            } else if entry.games.isEmpty {
                message("No games found for your teams.")
            } else {
                content
            }
        }
        .containerBackground(for: .widget) { Color.black }
        .widgetURL(entry.games.first?.link)
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryInline:
            if let g = entry.games.first { Text(g.state == 0 ? "\(g.status) \(g.leftName) – \(g.rightName)" : "\(g.leftName) \(g.leftScore)–\(g.rightScore) \(g.rightName)") }
        case .accessoryRectangular:
            if let g = entry.games.first {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(g.leftName)  \(g.state == 0 ? "vs" : "\(g.leftScore)–\(g.rightScore)")  \(g.rightName)").font(.headline).lineLimit(1).minimumScaleFactor(0.5)
                    Text(g.status).font(.caption)
                }
            }
        case .systemSmall:
            if let g = entry.games.first {
                VStack(spacing: 6) {
                    HStack {
                        TeamMark(file: g.leftLogo, abbr: g.leftName, size: 38)
                        Spacer()
                        TeamMark(file: g.rightLogo, abbr: g.rightName, size: 38)
                    }
                    HStack {
                        Text(g.leftName).font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.5)
                        Spacer()
                        Text(g.rightName).font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.5)
                    }
                    Text(g.state == 0 ? g.status : "\(g.leftScore) – \(g.rightScore)")
                        .font(.title3.weight(.heavy)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                    if g.state != 0 { Text(g.status).font(.caption2).foregroundStyle(g.state == 1 ? .green : .secondary) }
                }.foregroundStyle(.white)
            }
        case .systemLarge:
            VStack(spacing: 12) { ForEach(entry.games.prefix(4)) { g in Link(destination: g.link ?? URL(string: "scoreline://")!) { GameRow(game: g) } } }
        default:
            VStack(spacing: 10) { ForEach(entry.games.prefix(3)) { g in Link(destination: g.link ?? URL(string: "scoreline://")!) { GameRow(game: g) } } }
        }
    }

    private func message(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(.white).multilineTextAlignment(.center)
    }
}

struct FavouritesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FavouritesWidget", provider: FavouritesProvider()) { entry in
            FavouritesView(entry: entry)
        }
        .configurationDisplayName("My teams")
        .description("Live scores, the next game or the last result of the teams you follow.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}
