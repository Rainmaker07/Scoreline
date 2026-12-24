import SwiftUI

extension Color {
    init(watchHex: String) {
        var v: UInt64 = 0
        Scanner(string: watchHex).scanHexInt64(&v)
        self = Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}

/// Runs `work` when the page appears and again while it stays on screen.
private struct Polling: ViewModifier {
    @Environment(\.scenePhase) private var phase
    let seconds: () -> Double
    let work: () async -> Void

    func body(content: Content) -> some View {
        content.task(id: phase == .active) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                await work()
                try? await Task.sleep(nanoseconds: UInt64(seconds() * 1_000_000_000))
            }
        }
    }
}

extension View {
    func polling(every seconds: @escaping () -> Double, _ work: @escaping () async -> Void) -> some View {
        modifier(Polling(seconds: seconds, work: work))
    }
}

struct WatchLogo: View {
    let url: URL?
    let abbr: String
    var size: CGFloat = 24
    @State private var attempt = 0

    var body: some View {
        let urls = LogoURL.candidates(url)
        Group {
            if attempt < urls.count {
                CachedImage(url: urls[attempt]) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFit()
                    case .failure: Color.clear.onAppear { attempt += 1 }
                    case .empty: Circle().fill(.white.opacity(0.1))
                    }
                }
                .id(urls[attempt])
            } else {
                Text(abbr.prefix(3).uppercased())
                    .font(.system(size: size * 0.36, weight: .heavy))
                    .frame(width: size, height: size)
                    .background(Circle().fill(.white.opacity(0.15)))
            }
        }
        .frame(width: size, height: size)
    }
}

/// "Q4 2:10", "Final", "20:30", "Postponed"
private func statusText(_ g: Game) -> String {
    switch g.state {
    case .live: return g.statusText
    case .post: return Calendar.current.isDateInToday(g.date) ? g.statusText : "\(g.statusText) · \(Fmt.day(g.date))"
    case .pre: return g.isCalledOff ? g.statusText : Snapshot.when(g.date)
    }
}

private struct StatusRow: View {
    let game: Game
    var league = true

    var body: some View {
        // The date and time always show in full; the league only where there is room.
        ViewThatFits(in: .horizontal) {
            if league { row(withLeague: true) }
            row(withLeague: false)
        }
    }

    private func row(withLeague: Bool) -> some View {
        HStack(spacing: 4) {
            if game.state == .live { Circle().fill(.red).frame(width: 6, height: 6) }
            Text(statusText(game)).foregroundStyle(game.state == .live ? Color.red : Color.secondary)
            Spacer(minLength: 4)
            if withLeague { Text(game.league.pillShort).foregroundStyle(.secondary) }
        }
        .font(.caption2.weight(.semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

struct WatchGameRow: View {
    let game: Game
    var showLeague = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            line(game.ordered.left, game.ordered.right)
            line(game.ordered.right, game.ordered.left)
            StatusRow(game: game, league: showLeague)
        }
        .padding(.vertical, 4)
    }

    private func line(_ s: Side, _ other: Side) -> some View {
        let lost = game.state == .post && (Int(s.score ?? "") ?? 0) < (Int(other.score ?? "") ?? 0)
        return HStack(spacing: 6) {
            WatchLogo(url: s.logo, abbr: s.abbr, size: 22)
            Text(s.short).font(.body.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.65)
            Spacer(minLength: 4)
            if game.state != .pre {
                Text(s.score ?? "0").font(.title3.weight(.bold)).monospacedDigit()
            }
        }
        .foregroundStyle(lost ? Color.secondary : Color.white)
    }
}

// MARK: - Home

struct WatchHome: View {
    @EnvironmentObject private var store: WatchStore

    var body: some View {
        NavigationStack(path: $store.path) {
            List {
                Section("My Teams") {
                    if store.favorites.isEmpty {
                        Text("Follow teams in Scoreline on your iPhone. They appear here.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else if store.games.isEmpty {
                        if store.loaded {
                            Text("No games found.").font(.footnote).foregroundStyle(.secondary)
                        } else {
                            ProgressView().frame(maxWidth: .infinity)
                        }
                    } else {
                        ForEach(store.games) { g in
                            NavigationLink(value: WatchRoute.game(g)) { WatchGameRow(game: g) }
                        }
                    }
                }
                ForEach(store.todayLeagues) { league in
                    TodayGames(league: league, games: store.today[league.id] ?? [], hide: Set(store.games.map(\.id)))
                }
                Section("Leagues") {
                    ForEach(store.leagues) { league in
                        NavigationLink(value: WatchRoute.league(league.id)) {
                            Text(league.name).lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                }
            }
            .navigationTitle("Scoreline")
            .navigationDestination(for: WatchRoute.self) { route in destination(route) }
        }
        .polling(every: { store.anyLive ? 30 : 300 }) {
            await store.load()
            await store.loadToday()
        }
        .task { await openScreenshotPage() }
    }

    @ViewBuilder private func destination(_ route: WatchRoute) -> some View {
        switch route {
        case .league(let id): WatchLeague(league: League.byId(id) ?? League.all[0])
        case .table(let id, let teams): WatchTable(league: League.byId(id) ?? League.all[0], teams: teams)
        case .game(let g): WatchGame(leagueId: g.leagueId, gameId: g.id, date: g.date, game: g)
        case .link(let league, let id, let date): WatchGame(leagueId: league, gameId: id, date: date ?? Date(), game: nil)
        }
    }

    /// `-watchShot league:bl1`, `table:bl1:132` or `game:nba` (used by the GitHub build).
    private func openScreenshotPage() async {
        guard let spec = UserDefaults.standard.string(forKey: "watchShot") else { return }
        let parts = spec.split(separator: ":").map(String.init)
        guard parts.count > 1, let league = League.byId(parts[1]) else { return }
        switch parts[0] {
        case "league": store.path = [.league(league.id)]
        case "table": store.path = [.table(leagueId: league.id, teams: Array(parts.dropFirst(2)))]
        case "game":
            let today = Calendar.current.startOfDay(for: Date())
            let days = (0...7).compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: today) }
            if let g = ((try? await GameFeed.days(league, days)) ?? []).last(where: { $0.state == .post }) { store.path = [.game(g)] }
        default: break
        }
    }
}

/// Today's other games of one league.
private struct TodayGames: View {
    let league: League
    let games: [Game]
    let hide: Set<String>

    var body: some View {
        let shown = games.filter { !hide.contains($0.id) }
        Section {
            ForEach(shown) { g in
                NavigationLink(value: WatchRoute.game(g)) { WatchGameRow(game: g, showLeague: false) }
            }
            if shown.isEmpty {
                NavigationLink(value: WatchRoute.league(league.id)) {
                    Text("No other games today").font(.footnote).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("\(league.short) · Today")
        }
    }
}

// MARK: - League

struct WatchLeague: View {
    let league: League
    @EnvironmentObject private var store: WatchStore
    @State private var today: [Game] = []
    @State private var upcoming: [Game] = []
    @State private var recent: [Game] = []
    @State private var loaded = false

    static func sorted(_ list: [Game]) -> [Game] {
        list.sorted { ($0.state.sortRank, $0.date) < ($1.state.sortRank, $1.date) }
    }

    var body: some View {
        List {
            if league.hasStandings && !league.isCup {
                NavigationLink(value: WatchRoute.table(leagueId: league.id, teams: store.favorites.filter { $0.leagueId == league.id }.map(\.entityId))) {
                    Label("Table", systemImage: "list.number")
                }
            }
            if !loaded {
                ProgressView().frame(maxWidth: .infinity)
            }
            section("Today", today)
            section("Upcoming", Array(upcoming.prefix(10)))
            section("Yesterday", recent)
            if loaded && today.isEmpty && upcoming.isEmpty && recent.isEmpty {
                Text("No games this week.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(league.pillShort)
        .containerBackground(Color(watchHex: league.color).gradient.opacity(0.6), for: .navigation)
        .polling(every: { today.contains { $0.state == .live } ? 30 : 300 }) { await load() }
    }

    @ViewBuilder private func section(_ title: String, _ games: [Game]) -> some View {
        if !games.isEmpty {
            Section(title) {
                ForEach(games) { g in
                    NavigationLink(value: WatchRoute.game(g)) { WatchGameRow(game: g, showLeague: false) }
                }
            }
        }
    }

    private func load() async {
        if let list = try? await GameFeed.load(league, tab: .today) { today = Self.sorted(list) }
        if !today.isEmpty { loaded = true }
        // Other days only when today is empty: less to load on the watch.
        if today.isEmpty {
            if let list = try? await GameFeed.load(league, tab: .upcoming) { upcoming = list.sorted { $0.date < $1.date } }
            if let list = try? await GameFeed.load(league, tab: .yesterday) { recent = list }
        }
        loaded = true
    }
}

// MARK: - Game

struct WatchGame: View {
    let leagueId: String
    let gameId: String
    let date: Date
    @State var game: Game?
    @State private var missing = false

    private var league: League { League.byId(leagueId) ?? League.all[0] }

    var body: some View {
        ScrollView {
            if let g = game {
                VStack(spacing: 10) {
                    header(g)
                    if g.league.family == .basketball || g.league.family == .baseball { PeriodScores(game: g) }
                    if !g.scorers.isEmpty { scorers(g) }
                    if !g.events.isEmpty { rugby(g) }
                    if let note = g.note, !note.isEmpty {
                        Text(note).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    if g.league.hasStandings && !g.league.isCup {
                        NavigationLink(value: WatchRoute.table(leagueId: g.leagueId, teams: [g.home.id, g.away.id])) {
                            Label("Table", systemImage: "list.number")
                        }
                    }
                }
            } else if missing {
                Text("Couldn’t find this game.").font(.footnote).foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(league.pillShort)
        .containerBackground(Color(watchHex: league.color).gradient.opacity(0.6), for: .navigation)
        .polling(every: { nextLoad }) {
            if let fresh = await Snapshot.find(league, id: gameId, date: date) { game = fresh } else if game == nil { missing = true }
        }
    }

    private var nextLoad: Double {
        guard let game else { return 30 }
        switch game.state {
        case .live: return 20
        case .pre: return game.date.timeIntervalSinceNow < 900 ? 60 : 600
        case .post: return 900
        }
    }

    private func header(_ g: Game) -> some View {
        let l = g.ordered.left, r = g.ordered.right
        return VStack(spacing: 6) {
            // The score has the whole width between the logos: "109–114" must never be cut.
            HStack(spacing: 4) {
                WatchLogo(url: l.logo, abbr: l.abbr, size: 38)
                Group {
                    if g.state == .pre {
                        Text(g.isCalledOff ? "–" : Fmt.time(g.date)).font(.title3.weight(.bold))
                    } else {
                        let score = "\(l.score ?? "0")–\(r.score ?? "0")"
                        Text(score)
                            .font((score.count > 5 ? Font.title3 : Font.title2).weight(.heavy))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.4).allowsTightening(true)
                    }
                }
                .frame(maxWidth: .infinity)
                WatchLogo(url: r.logo, abbr: r.abbr, size: 38)
            }
            HStack(alignment: .top, spacing: 8) {
                teamName(l, .leading)
                teamName(r, .trailing)
            }
            HStack(spacing: 4) {
                if g.state == .live { Circle().fill(.red).frame(width: 6, height: 6) }
                Text(g.state == .pre && !g.isCalledOff ? Fmt.day(g.date) : statusText(g))
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(g.state == .live ? Color.red : Color.secondary)
        }
    }

    private func teamName(_ s: Side, _ edge: HorizontalAlignment) -> some View {
        Text(s.short).font(.caption2.weight(.semibold))
            .multilineTextAlignment(edge == .leading ? .leading : .trailing)
            // One word stays on one line instead of being hyphenated.
            .lineLimit(s.short.contains(" ") ? 2 : 1).minimumScaleFactor(0.55)
            .frame(maxWidth: .infinity, alignment: Alignment(horizontal: edge, vertical: .top))
    }

    private func scorers(_ g: Game) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(g.scorers.enumerated()), id: \.offset) { _, s in
                HStack(spacing: 6) {
                    let side = s.teamId == g.home.id ? g.home : g.away
                    WatchLogo(url: side.logo, abbr: side.abbr, size: 16)
                    Text(s.text).font(.footnote).lineLimit(2)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(8)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }

    private func rugby(_ g: Game) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(g.events.enumerated()), id: \.offset) { _, e in
                HStack(spacing: 6) {
                    let side = e.teamId == g.home.id ? g.home : g.away
                    WatchLogo(url: side.logo, abbr: side.abbr, size: 16)
                    Text("\(e.minute) \(e.player)").font(.footnote).lineLimit(2)
                    Spacer(minLength: 0)
                    Text(e.kind).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .padding(8)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Quarters (basketball) or innings (baseball, the last five).
private struct PeriodScores: View {
    let game: Game

    var body: some View {
        let l = game.ordered.left, r = game.ordered.right
        let count = max(l.linescores.count, r.linescores.count)
        if count > 0 {
            let shown = Array(max(0, count - 5)..<count)
            Grid(horizontalSpacing: 6, verticalSpacing: 3) {
                GridRow {
                    Text("").gridColumnAlignment(.leading)
                    ForEach(shown, id: \.self) { i in Text(label(i)).foregroundStyle(.secondary) }
                }
                row(l, shown)
                row(r, shown)
            }
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .frame(maxWidth: .infinity)
            .padding(8)
            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func label(_ i: Int) -> String {
        if game.league.family == .basketball && i >= 4 { return i == 4 ? "OT" : "\(i - 3)OT" }
        return String(i + 1)
    }

    private func row(_ s: Side, _ shown: [Int]) -> some View {
        GridRow {
            Text(s.abbr)
            ForEach(shown, id: \.self) { i in Text(i < s.linescores.count ? s.linescores[i] : "–") }
        }
    }
}

// MARK: - Table

struct WatchTable: View {
    let league: League
    /// Highlighted; the short table shows the places around them.
    let teams: [String]
    @State private var groups: [StandingGroup] = []
    @State private var full = false
    @State private var loaded = false

    var body: some View {
        List {
            if groups.isEmpty {
                if loaded {
                    Text("No table available.").font(.footnote).foregroundStyle(.secondary)
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            ForEach(shownGroups) { group in
                Section {
                    ForEach(places(group), id: \.row.id) { p in line(p.rank, p.row) }
                } header: {
                    if groups.count > 1 { Text(group.name) }
                }
            }
            if !groups.isEmpty && !teams.isEmpty {
                Button(full ? "Show fewer" : "Full table") { full.toggle() }
            }
        }
        .navigationTitle("Table")
        .containerBackground(Color(watchHex: league.color).gradient.opacity(0.6), for: .navigation)
        .polling(every: { 300 }) {
            if league.provider == .bbl {
                if let list = try? await BBL.standings() { groups = list }
            } else if let list = try? await ESPN.standings(league, divisions: false) {
                groups = list
            }
            loaded = true
        }
    }

    private struct Place { let rank: Int; let row: StandingRow }

    private var shownGroups: [StandingGroup] {
        let mine = groups.filter { g in g.rows.contains { teams.contains($0.id) } }
        return full || mine.isEmpty ? groups : mine
    }

    private func places(_ group: StandingGroup) -> [Place] {
        let all = sortRows(league, group.rows, divisions: false).enumerated().map { Place(rank: $0.offset + 1, row: $0.element) }
        let mine = all.indices.filter { teams.contains(all[$0].row.id) }
        guard !full, !mine.isEmpty else { return all }
        let near = all.indices.filter { i in mine.contains { abs($0 - i) <= 2 } }
        return near.map { all[$0] }
    }

    private func line(_ rank: Int, _ row: StandingRow) -> some View {
        let mine = teams.contains(row.id)
        return HStack(spacing: 6) {
            Text(String(rank)).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary).frame(width: 20, alignment: .trailing)
            WatchLogo(url: row.logo, abbr: row.abbr, size: 20)
            Text(row.short).font(.footnote.weight(mine ? .heavy : .semibold)).lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 2)
            Text(value(row)).font(.footnote.weight(.bold)).monospacedDigit()
        }
        .listRowBackground(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(mine ? 0.28 : 0.1)))
    }

    /// Points in football and rugby, wins and losses in US sports and the BBL.
    private func value(_ row: StandingRow) -> String {
        switch league.family {
        case .soccer, .rugby: return row.stats["points"] ?? "–"
        default: return "\(row.stats["wins"] ?? "0")–\(row.stats["losses"] ?? "0")"
        }
    }
}
