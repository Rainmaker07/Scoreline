import SwiftUI
import UIKit
import WidgetKit

struct FavouritesEntry: TimelineEntry {
    let date: Date
    let games: [WidgetGameData]
    let hasFavorites: Bool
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

    /// The same loaders as the app (ESPN, 3. Liga, BBL, EuroLeague), so names and states match.
    private func load() async -> FavouritesEntry {
        let favs = Array(WidgetShare.load().prefix(12))
        if favs.isEmpty { return FavouritesEntry(date: Date(), games: [], hasFavorites: false) }
        // The leagues of your first teams, then the cups and European or tournament games of those teams:
        // at most nine, to keep the widget quick.
        var ordered: [String] = []
        for id in favs.map(\.leagueId) where !ordered.contains(id) { ordered.append(id) }
        for id in favs.flatMap({ ($0.also ?? [:]).keys.sorted() }) where !ordered.contains(id) { ordered.append(id) }
        let leagues = ordered.prefix(9).compactMap(League.byId)

        // Yesterday to tomorrow first; the days after only for teams that still have no next game.
        let near = await Self.fetch(leagues, days: -1...1)
        var games = near.games
        let waiting = leagues.filter { league in
            // Sources with the whole season have already given everything.
            guard Self.byDay(league) else { return false }
            return favs.contains { fav in
                let mine = Self.leagueIds(of: fav)
                return mine.contains(league.id) && !mine.contains { id in
                    (games[id] ?? []).contains { Self.plays(fav.teamId, in: $0) && $0.state != .post }
                }
            }
        }
        if !waiting.isEmpty && !games.isEmpty {
            let later = await Self.fetch(waiting, days: 2...5)
            for (id, list) in later.games { games[id, default: []] += list }
        }

        var picked: [(Int, Date, Game, WidgetFavorite)] = []
        var seen = Set<String>()
        let soon = Date().addingTimeInterval(-3 * 3600)
        for fav in favs {
            let mine = Self.leagueIds(of: fav).flatMap { games[$0] ?? [] }.filter { Self.plays(fav.teamId, in: $0) }
            let live = mine.first { $0.state == .live }
            let next = mine.filter { $0.state == .pre && ($0.date > soon || $0.isCalledOff) }.min { $0.date < $1.date }
            let done = mine.filter { $0.state == .post }.max { $0.date < $1.date }
            guard let g = live ?? next ?? done, seen.insert(g.leagueId + g.id).inserted else { continue }
            picked.append((g.state == .live ? 0 : g.state == .pre ? 1 : 2, g.date, g, fav))
        }
        // Offline: what was shown last.
        if near.failed && picked.isEmpty {
            let last = WidgetShare.loadLast().filter { g in favs.contains { $0.key == g.favKey } }
            if !last.isEmpty { return FavouritesEntry(date: Date(), games: last, hasFavorites: true) }
        }
        picked.sort { x, y in
            if x.0 != y.0 { return x.0 < y.0 }
            return x.0 == 2 ? x.1 > y.1 : x.1 < y.1
        }
        var out: [WidgetGameData] = []
        for p in picked.prefix(4) { out.append(await Self.data(p.2, fav: p.3)) }
        WidgetShare.saveLast(out)
        return FavouritesEntry(date: Date(), games: out, hasFavorites: true)
    }

    private static func leagueIds(of fav: WidgetFavorite) -> [String] {
        [fav.leagueId] + (fav.also ?? [:]).keys.sorted()
    }

    private static func plays(_ teamId: String, in g: Game) -> Bool { g.home.id == teamId || g.away.id == teamId }

    /// ESPN hands out one day at a time; the others the season (or the current round).
    private static func byDay(_ league: League) -> Bool { league.provider == .espn }

    /// Games of several leagues, side by side. `failed`: at least one didn't load.
    private static func fetch(_ leagues: [League], days: ClosedRange<Int>) async -> (games: [String: [Game]], failed: Bool) {
        let cal = Calendar.current
        let dates = days.compactMap { cal.date(byAdding: .day, value: $0, to: cal.startOfDay(for: Date())) }
        return await withTaskGroup(of: (String, [Game]?).self) { group -> (games: [String: [Game]], failed: Bool) in
            for league in leagues {
                group.addTask {
                    if league.provider == .openliga { return (league.id, try? await OpenLiga.games(league)) }
                    if league.source.wholeSchedule { return (league.id, try? await league.source.schedule(league)) }
                    return (league.id, try? await GameFeed.days(league, dates))
                }
            }
            var games: [String: [Game]] = [:]
            var failed = false
            for await (id, list) in group {
                if let list { games[id] = list } else { failed = true }
            }
            return (games, failed)
        }
    }

    private static func data(_ g: Game, fav: WidgetFavorite) async -> WidgetGameData {
        let l = g.ordered.left, r = g.ordered.right
        let state = g.state == .live ? 1 : g.state == .pre ? 0 : 2
        var status = g.statusText
        if state == 0 && !g.isCalledOff {
            status = Calendar.current.isDateInToday(g.date) ? Fmt.time(g.date) : "\(Fmt.day(g.date)) \(Fmt.time(g.date))"
        }
        // The followed team's logo was saved by the app; the opponent's is fetched here.
        var logos: [String?] = []
        for side in [l, r] {
            if side.id == fav.teamId { logos.append(fav.logoFile) } else { logos.append(await logo(side.logo)) }
        }
        return WidgetGameData(
            id: g.id, leagueId: g.leagueId, state: state, date: g.date, status: status,
            leftName: l.short, rightName: r.short,
            leftScore: state == 0 ? "" : (l.score ?? "0"), rightScore: state == 0 ? "" : (r.score ?? "0"),
            leftLogo: logos[0], rightLogo: logos[1],
            favKey: fav.key)
    }

    /// Opponent logos are cached in the App Group folder after the first download; returns the file name.
    private static func logo(_ url: URL?) async -> String? {
        guard let url else { return nil }
        let name = SharedStore.logoName(for: url)
        if SharedStore.logo(file: name) != nil { return name }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        guard let (data, _) = try? await URLSession.shared.data(for: request), let img = UIImage(data: data) else { return nil }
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
