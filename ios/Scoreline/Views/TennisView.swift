import SwiftUI

// MARK: - Tennis home: tournaments + rankings

struct TennisView: View {
    var refresh = 0
    @State private var tab = UserDefaults.standard.integer(forKey: "shotTennisTab")

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("", selection: $tab) {
                Text("Tournaments").tag(0)
                Text("Rankings").tag(1)
            }
            .pickerStyle(.segmented)
            if tab == 0 { TournamentList(refresh: refresh) } else { RankingsList(refresh: refresh) }
        }
    }
}

/// What the tennis page puts first.
enum TennisHome {
    private static func weight(_ t: TennisTier) -> Int {
        switch t {
        case .slam: return 0
        case .finals: return 1
        case .masters: return 2
        case .t500: return 3
        case .team: return 4
        case .t250: return 5
        }
    }

    /// The biggest tournament on now; otherwise a Grand Slam within two months, or whatever is next.
    static func hero(_ all: [TournamentSummary], now: Date = Date()) -> TournamentSummary? {
        // Team events from Wikipedia have estimated dates.
        let dated = all.filter { $0.wikiTitle == nil }
        let live = dated.filter { now >= $0.start && now <= $0.end }
        if let biggest = live.min(by: { weight($0.tier) < weight($1.tier) }) { return biggest }
        let next = dated.filter { $0.start > now }.sorted { $0.start < $1.start }
        if let slam = next.first(where: { $0.tier == .slam }), slam.start.timeIntervalSince(now) < 60 * 86_400 { return slam }
        return next.first
    }
}

private struct TournamentList: View {
    var refresh = 0
    @State private var year = TournamentList.currentSeason
    @State private var tier: TennisTier?

    private static var calendarYear: Int { Calendar.current.component(.year, from: Date()) }
    /// In December the tour is between seasons: show the coming one.
    private static var currentSeason: Int {
        Calendar.current.component(.month, from: Date()) == 12 ? calendarYear + 1 : calendarYear
    }
    private var years: [Int] {
        let y = Self.calendarYear
        return (Calendar.current.component(.month, from: Date()) >= 11 ? [y + 1] : []) + [y, y - 1, y - 2]
    }

    var body: some View {
        Loader(id: "season-\(year)", load: { try await Tennis.season(year) }) { all in
            let list = all.filter { tier == nil || $0.tier == tier }
            let today = Calendar.current.startOfDay(for: Date())
            let coming = list.filter { $0.end >= today }.sorted { $0.start < $1.start }
            let done = list.filter { $0.end < today }.sorted { $0.start > $1.start }
            VStack(alignment: .leading, spacing: 12) {
                if year >= Self.currentSeason, let hero = TennisHome.hero(all) {
                    TournamentHero(t: hero)
                }
                HStack {
                    Text(coming.isEmpty ? "Results" : "Coming up").font(.headline)
                    Spacer()
                    filter
                }
                .padding(.horizontal, 4)
                if !coming.isEmpty { timeline(coming) }
                if !done.isEmpty {
                    if !coming.isEmpty { Text("Results").font(.headline).padding(.horizontal, 4) }
                    timeline(done)
                }
                if list.isEmpty { MessageCard(text: "No tournaments found.") }
            }
        }
    }

    private var filter: some View {
        Menu {
            Picker("Season", selection: $year) {
                ForEach(years, id: \.self) { Text(String($0)).tag($0) }
            }
            Picker("Level", selection: $tier) {
                Text("All levels").tag(TennisTier?.none)
                ForEach(TennisTier.allCases, id: \.self) { Text($0.label).tag(TennisTier?.some($0)) }
            }
        } label: {
            HStack(spacing: 5) {
                Text("\(String(year)) · \(tier?.label ?? "All")")
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .font(.footnote.weight(.bold))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.12), in: Capsule())
        }
    }

    private func timeline(_ items: [TournamentSummary]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, t in
                if i > 0 { Divider().overlay(Theme.separator) }
                TournamentRow(t: t)
            }
        }
        .card(padding: 14)
    }
}

/// The large card for the tournament on now or coming next.
private struct TournamentHero: View {
    let t: TournamentSummary

    var body: some View {
        NavigationLink(value: Route.tournament(t)) {
            VStack(alignment: .leading, spacing: 4) {
                Text(kicker).font(.caption.weight(.heavy)).opacity(0.8)
                Text(t.name).font(.scaled(size: 28, weight: .heavy)).multilineTextAlignment(.leading)
                Text([t.venue, Fmt.range(t.start, t.end)].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote).opacity(0.85)
                countdown.padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(LinearGradient(colors: [color, color.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var kicker: String {
        if t.isLive { return "ON NOW" }
        return t.tier == .slam ? "NEXT GRAND SLAM" : "NEXT"
    }

    @ViewBuilder private var countdown: some View {
        if t.isLive {
            HStack(spacing: 6) { LivePulse(); Text("Until \(Fmt.day(t.end))").font(.headline) }
        } else {
            let cal = Calendar.current
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: t.start)).day ?? 0
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if days > 1 {
                    Text(String(days)).font(.scaled(size: 40, weight: .heavy))
                    Text("days to go").font(.subheadline.weight(.semibold))
                } else {
                    Text(days == 1 ? "Starts tomorrow" : "Starts today").font(.title3.weight(.bold))
                }
            }
        }
    }

    private var color: Color {
        let n = t.name.lowercased()
        if t.tier == .slam {
            if n.contains("australian") { return Color(hex: "1e6fd9") }
            if n.contains("french") || n.contains("roland") { return Color(hex: "c05621") }
            if n.contains("wimbledon") { return Color(hex: "276749") }
            return Color(hex: "2b4c9b")
        }
        return Color(hex: t.tier.color).opacity(0.75)
    }
}

struct TierBadge: View {
    let tier: TennisTier
    /// Tournament name: picks the Grand Slam's own logo and the ATP Finals / Next Gen logo.
    var name: String? = nil
    private let height: CGFloat = 15

    var body: some View {
        if let asset {
            // Bundled ATP 250 / 500 / Masters 1000 badges, about the height of the text's capitals.
            Image(asset).resizable().scaledToFit().frame(height: height).frame(maxWidth: 38)
        } else if let remote {
            CachedImage(url: remote.url) { phase in
                if case .success(let img) = phase {
                    img.resizable().scaledToFit()
                        .frame(height: remote.light ? height - 2 : height).frame(maxWidth: 38)
                        .padding(remote.light ? 1.5 : 0)
                        .background(remote.light ? Color.white.opacity(0.9) : .clear, in: RoundedRectangle(cornerRadius: 3))
                } else {
                    textBadge
                }
            }
        } else {
            textBadge
        }
    }

    private var asset: String? {
        switch tier {
        case .t500: return "ATP500"
        case .t250: return "ATP250"
        case .masters: return "Masters1000"
        default: return nil
        }
    }

    /// Grand Slam and Finals logos (light backing for dark ones).
    private var remote: (url: URL?, light: Bool)? {
        let n = (name ?? "").lowercased()
        switch tier {
        case .slam:
            guard let slam = Slam.all.first(where: { n.contains($0.name.lowercased()) || n.contains($0.name.split(separator: " ").first!.lowercased()) }) else { return nil }
            return (LogoAssets.slam(slam.id), slam.id == "wim" || slam.id == "rg")
        case .finals:
            return (WikiLogo.url(for: n.contains("next gen") ? "Next Generation ATP Finals" : "ATP Finals"), false)
        default:
            return nil
        }
    }

    private var textBadge: some View {
        Text(tier.badge)
            .font(.scaled(size: 9, weight: .heavy))
            .foregroundStyle(Color(hex: tier.color))
            .padding(.horizontal, 5)
            .frame(height: height)
            .background(Color(hex: tier.color).opacity(0.18), in: RoundedRectangle(cornerRadius: 5))
    }
}

private struct TournamentRow: View {
    let t: TournamentSummary
    var body: some View {
        NavigationLink(value: Route.tournament(t)) {
            HStack(spacing: 12) {
                Capsule().fill(Color(hex: t.tier.color)).frame(width: 4, height: 36)
                VStack(spacing: 0) {
                    Text(String(Calendar.current.component(.day, from: t.start))).font(.scaled(size: 19, weight: .heavy))
                    Text(month).font(.caption2.weight(.bold)).foregroundStyle(Theme.secondary)
                }
                .frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.name).font(.subheadline.weight(.semibold))
                        .lineLimit(2).multilineTextAlignment(.leading)
                    Text(subtitle).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if t.isLive { LivePulse() }
                Text(t.tier == .slam ? "SLAM" : t.tier.badge)
                    .font(.scaled(size: 10, weight: .heavy))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color(hex: t.tier.color).opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var month: String {
        Fmt.month(t.start).uppercased()
    }

    private var subtitle: String {
        if let champion = t.champion { return "🏆 \(champion)" }
        if t.tier == .team && t.wikiTitle != nil { return Fmt.month(t.start) }
        return t.venue ?? Fmt.range(t.start, t.end)
    }
}

// MARK: - Rankings

private struct RankingsList: View {
    var refresh = 0
    @AppStorage("atpRankingKind") private var kind = 0   // 0 ATP Rankings, 1 Race
    @State private var raceTitle = "Race to Turin"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextTabs(items: [0, 1], selection: $kind) { $0 == 0 ? "ATP Rankings" : raceTitle }
            if kind == 0 { ATPRankingsList(refresh: refresh) } else { RaceList(refresh: refresh, title: $raceTitle) }
        }
    }
}

/// Year-to-date race to the ATP Finals; the top 8 qualify.
private struct RaceList: View {
    var refresh = 0
    @Binding var title: String
    private var year: Int { Calendar.current.component(.year, from: Date()) }

    var body: some View {
        Loader(id: "atp-race-\(year)", load: { () async throws -> (title: String, entries: [ATPRace.Entry], ids: [String: String], photos: [String: URL]) in
            let race = try await ATPRace.load(year: year)
            // ESPN ids and headshots from the 52-week ranking, matched by name.
            let ranks = (try? await Tennis.rankings()) ?? []
            // Matched without accents ("Jódar" = "Jodar"), with the surname as a fallback.
            func key(_ n: String) -> String { n.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .init(identifier: "en")) }
            var ids: [String: String] = [:], photos: [String: URL] = [:]
            var bySurname: [String: [RankingEntry]] = [:]
            for r in ranks {
                ids[key(r.name)] = r.playerId
                if let h = r.headshot { photos[key(r.name)] = h }
                if let last = r.name.split(separator: " ").last { bySurname[key(String(last)), default: []].append(r) }
            }
            for e in race.entries where ids[key(e.name)] == nil {
                if let last = e.name.split(separator: " ").last, let only = bySurname[key(String(last))], only.count == 1 {
                    ids[key(e.name)] = only[0].playerId
                    if let h = only[0].headshot { photos[key(e.name)] = h }
                }
            }
            return (race.title, race.entries, ids, photos)
        }) { race in
            if race.entries.isEmpty {
                MessageCard(text: Calendar.current.component(.month, from: Date()) == 1
                            ? "The " + String(year) + " race starts with the first tournaments."
                            : "The \(race.title) table isn’t on Wikipedia right now.")
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    CardTitle(race.title)
                    ForEach(Array(race.entries.enumerated()), id: \.element.id) { i, e in
                        if i == 8 {
                            HStack(spacing: 6) {
                                Rectangle().fill(Color.white.opacity(0.5)).frame(height: 1.5)
                                Text("FINALS QUALIFICATION").font(.scaled(size: 9, weight: .bold)).foregroundStyle(Theme.secondary)
                                    .fixedSize()
                                Rectangle().fill(Color.white.opacity(0.5)).frame(height: 1.5)
                            }
                            .padding(.vertical, 4)
                        } else if i > 0 {
                            Divider().overlay(Theme.separator)
                        }
                        let k = e.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .init(identifier: "en"))
                        NavigationLink(value: Route.tennisPlayer(id: race.ids[k] ?? "", name: e.name)) {
                            HStack(spacing: 10) {
                                Text("\(e.rank)").font(.subheadline.weight(.bold)).monospacedDigit().frame(width: 30, alignment: .leading)
                                TennisPhoto(name: e.name, espn: race.photos[k], size: 30)
                                Text(e.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                if e.qualified {
                                    Text("Q").font(.scaled(size: 10, weight: .heavy)).foregroundStyle(.black)
                                        .frame(width: 16, height: 16).background(Theme.win, in: Circle())
                                }
                                Spacer()
                                Text(e.points).font(.subheadline).monospacedDigit().foregroundStyle(Theme.secondary)
                            }
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Text("Year-to-date points (Wikipedia). The top 8 qualify for the ATP Finals.")
                        .font(.caption2).foregroundStyle(Theme.tertiary).padding(.top, 6)
                }
                .card(padding: 14)
                .onAppear { title = race.title }
            }
        }
    }
}

private struct ATPRankingsList: View {
    var refresh = 0
    @State private var limit = 50
    @EnvironmentObject private var store: AppStore

    var body: some View {
        Loader(id: "rankings", load: { try await Tennis.rankings() }) { ranks in
            let starred = store.favoriteNames(kind: .tennisPlayer)
            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    CardTitle(ranks.first?.season.map { "ATP Rankings · end of " + String($0) } ?? "ATP Rankings")
                    ForEach(Array(ranks.prefix(limit).enumerated()), id: \.element.id) { i, r in
                        if i > 0 { Divider().overlay(Theme.separator) }
                        NavigationLink(value: Route.tennisPlayer(id: r.playerId, name: r.name)) {
                            HStack(spacing: 10) {
                                Text("\(r.rank)").font(.subheadline.weight(.bold)).monospacedDigit().frame(width: 30, alignment: .leading)
                                Group {
                                    if r.movement > 0 { Text("▲\(r.movement)").foregroundStyle(Theme.win) }
                                    else if r.movement < 0 { Text("▼\(-r.movement)").foregroundStyle(Theme.live) }
                                    else { Text("–").foregroundStyle(Theme.tertiary) }
                                }
                                .font(.scaled(size: 10, weight: .bold))
                                .frame(width: 26, alignment: .leading)
                                TennisPhoto(name: r.name, espn: r.headshot, size: 30)
                                if let f = r.flag {
                                    CachedImage(url: f) { $0.resizable().scaledToFill() } placeholder: { Theme.card2 }
                                        .frame(width: 20, height: 14).clipShape(RoundedRectangle(cornerRadius: 2))
                                }
                                // Same size for every name; long ones use the first initial ("A. Zverev").
                                ViewThatFits(in: .horizontal) {
                                    Text(r.name).lineLimit(1)
                                    Text(shortForm(r.name)).lineLimit(1)
                                }
                                .font(.subheadline.weight(.semibold))
                                if starred.contains(r.name.lowercased()) {
                                    Image(systemName: "star.fill").font(.scaled(size: 10)).foregroundStyle(.yellow)
                                }
                                Spacer()
                                Text(Int(r.points).formatted()).font(.subheadline).monospacedDigit().foregroundStyle(Theme.secondary)
                            }
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .card(padding: 14)
                if ranks.count > limit {
                    Button("Show more") { limit += 100 }.font(.subheadline.weight(.semibold))
                }
            }
        }
    }
}

// MARK: - Tournament page

struct TournamentView: View {
    let t: TournamentSummary
    private let draw = "mens-singles"
    @State private var round: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let wiki = t.wikiTitle {
                    if wiki.contains("Laver") {
                        LaverCupView(year: Calendar.current.component(.year, from: t.start), finished: Date() > t.end, after: t.end.addingTimeInterval(86_400))
                    } else if wiki.contains("Davis") {
                        DavisCupView(title: wiki, finished: Date() > t.end, after: t.end.addingTimeInterval(86_400))
                    } else {
                        WikiEventView(title: wiki, finished: Date() > t.end, after: t.end.addingTimeInterval(86_400))
                    }
                } else {
                    Loader(id: "\(t.id)-\(draw)",
                           poll: { (ev: TennisEvent?) in
                               if ev?.matches.contains(where: { $0.state == .live }) ?? false { return 30 }
                               // While the tournament is on, look for matches starting.
                               let on = Date() > t.start.addingTimeInterval(-86_400) && Date() < t.end.addingTimeInterval(86_400)
                               return on ? 180 : nil
                           },
                           load: { try await Tennis.tournament(t, grouping: draw) }) { ev in
                        if let ev {
                            DrawBody(event: ev, summary: t, round: $round)
                        } else {
                            MessageCard(text: "\(t.name) hasn’t started yet.")
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(PageBackground(color: "1b4d3e"))
        .navigationTitle(t.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}

private struct DrawBody: View {
    let event: TennisEvent
    let summary: TournamentSummary
    @Binding var round: String?

    var body: some View {
        let present = Set(event.matches.map(\.round))
        let rounds = ESPN.tennisRoundOrder.filter { present.contains($0) }
        let started = rounds.last { r in event.matches.contains { $0.round == r && $0.state != .pre } }
        let active = round.flatMap { rounds.contains($0) ? $0 : nil } ?? started ?? rounds.first
        let matches = event.matches.filter { $0.round == active }.sorted { ($0.state.sortRank, $0.date) < ($1.state.sortRank, $1.date) }
        let counts = Dictionary(grouping: event.matches, by: \.round).mapValues(\.count)

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                TournamentLogo(t: summary, size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(Tennis.cleanName(event.name)).font(.title3.weight(.heavy)).lineLimit(2).minimumScaleFactor(0.8)
                        TierBadge(tier: summary.tier, name: summary.name)
                    }
                    // Main-draw dates from the season index (ESPN's event dates include qualifying).
                    if let s = Optional(summary.start), let e = Optional(summary.end) {
                        Text("\(Fmt.range(s, e)) \(String(Calendar.current.component(.year, from: e)))\(event.venue.map { " · \($0)" } ?? "")")
                            .font(.footnote).foregroundStyle(Theme.secondary)
                    }
                    if let c = event.champion {
                        HStack(spacing: 6) {
                            Image(systemName: "trophy.fill").foregroundStyle(.yellow)
                            (Text("Champion: ") + Text(c).bold())
                        }
                        .font(.subheadline)
                        .padding(.top, 2)
                    }
                }
            }
            .card()

            if rounds.isEmpty {
                MessageCard(text: "The main draw hasn’t been published yet.")
            } else {
                ChipRow(items: rounds, selected: active, title: { ESPN.roundLabel($0, matchesInRound: counts[$0] ?? 0) }) { round = $0 }
                if active == "Group Stage" || active == "Round Robin" {
                    let groups = Tennis.groups(event.matches)
                    ForEach(Array(groups.enumerated()), id: \.offset) { i, rows in
                        GroupTable(title: "Group \(i == 0 ? "A" : i == 1 ? "B" : String(i + 1))", rows: rows)
                    }
                }
                LazyVStack(spacing: 12) { ForEach(matches) { MatchCard(match: $0) } }
            }
        }
    }
}

private struct GroupTable: View {
    let title: String
    let rows: [Tennis.GroupRow]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CardTitle(title)
            HStack {
                Text("Player").frame(maxWidth: .infinity, alignment: .leading)
                Text("W-L").frame(width: 40)
                Text("Sets").frame(width: 44)
                Text("Games").frame(width: 50)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Theme.secondary)
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                HStack {
                    HStack(spacing: 6) {
                        if let f = r.flag {
                            CachedImage(url: f) { $0.resizable().scaledToFill() } placeholder: { Theme.card2 }
                                .frame(width: 18, height: 12).clipShape(RoundedRectangle(cornerRadius: 2))
                        }
                        Text(r.name).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(r.wins)-\(r.losses)").fontWeight(.bold).frame(width: 40)
                    Text("\(r.setsWon)-\(r.setsLost)").frame(width: 44)
                    Text("\(r.gamesWon)-\(r.gamesLost)").frame(width: 50)
                }
                .font(.subheadline)
                .monospacedDigit()
                .padding(.vertical, 4)
                .overlay(alignment: .leading) {
                    if i < 2 { Rectangle().fill(Theme.win).frame(width: 3).offset(x: -10) }
                }
            }
            Text("Top two advance to the semifinals.").font(.caption2).foregroundStyle(Theme.tertiary)
        }
        .card()
    }
}

// MARK: - Team events from Wikipedia (Davis Cup, Laver Cup, NBA Cup)

struct WikiEventView: View {
    let title: String
    var finished = false
    var after: Date? = nil

    var body: some View {
        Loader(id: "wiki-\(title)", load: { try await WikiEvents.sections(title, finished: finished, after: after) }) { sections in
            VStack(alignment: .leading, spacing: 14) {
                if sections.isEmpty {
                    MessageCard(text: "No results on Wikipedia for \(title) yet.")
                }
                ForEach(sections) { sec in
                    SectionHeader(title: sec.title)
                    ForEach(Array(sec.tables.enumerated()), id: \.offset) { _, t in WikiTableCard(table: t) }
                    if !sec.results.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            CardTitle("Results")
                            ForEach(Array(sec.results.enumerated()), id: \.offset) { i, r in
                                if i > 0 { Divider().overlay(Theme.separator) }
                                Text(r).font(.subheadline).padding(.vertical, 7)
                            }
                        }
                        .card()
                    }
                }
                Text("From Wikipedia (CC BY-SA). Updated by volunteers, usually within a day.")
                    .font(.caption2).foregroundStyle(Theme.tertiary)
            }
        }
    }
}

/// A Wikipedia table: first column wide, the rest compact; scrolls only if it must.
struct WikiTableCard: View {
    let table: WikiTable
    var body: some View {
        let header = table.rows.first ?? []
        let rows = Array(table.rows.dropFirst()).filter { $0 != header }
        VStack(alignment: .leading, spacing: 6) {
            if !table.caption.isEmpty { CardTitle(table.caption) }
            ViewThatFits(in: .horizontal) {
                grid(header, rows, compact: true)
                ScrollView(.horizontal, showsIndicators: false) { grid(header, rows, compact: false) }
            }
        }
        .card()
    }

    private func grid(_ header: [String], _ rows: [[String]], compact: Bool) -> some View {
        let nameCol = header.firstIndex { ["team", "player", "nation", "country", "team / player"].contains($0.lowercased()) } ?? 0
        return VStack(alignment: .leading, spacing: 0) {
            row(header, nameCol: nameCol, isHeader: true, compact: compact)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                Divider().overlay(Theme.separator)
                row(r, nameCol: nameCol, isHeader: false, compact: compact)
            }
        }
    }

    private func row(_ cells: [String], nameCol: Int, isHeader: Bool, compact: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(cells.enumerated()), id: \.offset) { i, c in
                if i == nameCol {
                    Text(c).lineLimit(2).minimumScaleFactor(0.8)
                        .frame(minWidth: compact ? 0 : 140, maxWidth: compact ? .infinity : 180, alignment: .leading)
                } else {
                    Text(c).lineLimit(1).minimumScaleFactor(0.7).frame(minWidth: 26, alignment: .trailing)
                }
            }
        }
        .font(isHeader ? .caption2.weight(.semibold) : .footnote)
        .foregroundStyle(isHeader ? Theme.secondary : .white)
        .monospacedDigit()
        .padding(.vertical, 6)
    }
}

private struct MatchCard: View {
    let match: TennisMatch

    var body: some View {
        let done = match.state == .post
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(match.court ?? "")
                Spacer()
                if match.state == .live {
                    HStack(spacing: 5) { LivePulse(); Text("Live") }.foregroundStyle(Theme.live)
                } else if done {
                    Text(Fmt.day(match.date))
                } else {
                    Text("\(Fmt.day(match.date)) · \(Fmt.time(match.date))")
                }
            }
            .font(.caption)
            .foregroundStyle(Theme.secondary)
            ForEach(0..<2, id: \.self) { i in
                PlayerLine(p: match.players[i], other: match.players[1 - i], done: done)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct PlayerLine: View {
    let p: TennisPlayer
    let other: TennisPlayer
    let done: Bool
    @EnvironmentObject private var store: AppStore

    var body: some View {
        let single = !p.id.contains("-") && !p.id.isEmpty && p.name != "TBD"
        if single {
            NavigationLink(value: Route.tennisPlayer(id: p.id, name: p.name)) { line }.buttonStyle(.plain)
        } else {
            line
        }
    }

    private var line: some View {
        let lost = done && p.winner != true
        let starred = store.favoriteNames(kind: .tennisPlayer).contains(p.name.lowercased())
        return HStack {
            HStack(spacing: 8) {
                if let f = p.flag {
                    CachedImage(url: f) { $0.resizable().scaledToFill() } placeholder: { Theme.card2 }
                        .frame(width: 20, height: 14)
                        .clipShape(RoundedRectangle(cornerRadius: 2))
                }
                if starred { Image(systemName: "star.fill").font(.scaled(size: 10)).foregroundStyle(.yellow) }
                Text(p.name).font(.scaled(size: 15, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.85)
                if let s = p.seed { Text("(\(s))").font(.caption.weight(.semibold)).foregroundStyle(Theme.secondary) }
                if done && p.winner == true { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(Theme.win) }
            }
            .foregroundStyle(lost ? Theme.secondary : .white)
            Spacer()
            HStack(spacing: 14) {
                ForEach(Array(p.sets.enumerated()), id: \.offset) { i, s in
                    let lostSet = i < other.sets.count && s.games < other.sets[i].games
                    Text("\(s.games)")
                        .foregroundStyle(lostSet ? Theme.tertiary : .white)
                        .frame(width: 16)
                        .overlay(alignment: .topTrailing) {
                            if let tb = s.tiebreak {
                                Text("\(tb)").font(.scaled(size: 9)).foregroundStyle(Theme.secondary).offset(x: 8, y: -3)
                            }
                        }
                }
            }
            .font(.scaled(size: 17, weight: .bold))
            .monospacedDigit()
            .padding(.trailing, 8) // room for tie-break superscripts
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}

struct SlamLogo: View {
    let slam: Slam
    var size: CGFloat = 40
    var body: some View {
        if let url = LogoAssets.slam(slam.id) {
            LogoView(url: url, fallback: slam.short, size: size)
        } else {
            Text(slam.short)
                .font(.scaled(size: size * 0.28, weight: .heavy))
                .frame(width: size, height: size)
                .background(Color(hex: slam.color), in: Circle())
        }
    }
}

/// Tennis player photo: ESPN's headshot, or the player's Wikipedia photo when ESPN has none.
struct TennisPhoto: View {
    let name: String
    let espn: URL?
    var size: CGFloat = 30
    @State private var resolved: (name: String, url: URL?)?

    var body: some View {
        CustomPhotoOr(kind: .tennis, name: name, size: size) { lookedUp }
    }

    private var lookedUp: some View {
        let url = resolved?.name == name ? resolved?.url : nil
        return CachedImage(url: url) { $0.resizable().scaledToFill() } placeholder: {
            Image(systemName: "person.fill").foregroundStyle(Theme.secondary)
        }
        .frame(width: size, height: size)
        .background(Theme.card2)
        .clipShape(Circle())
        .task(id: name) {
            // Lists stay uniform: ESPN headshot or a silhouette, never a Wikipedia action photo.
            let u = await TennisPhotos.url(name: name, espn: espn, wikipedia: false)
            resolved = (name, u)
        }
    }
}

enum TennisPhotos {
    private static let cache = LookupCache()

    /// ESPN first; then studio headshots from ATP Tour and SofaScore (same style as ESPN's);
    /// Wikipedia only where allowed (player page header).
    static func url(name: String, espn: URL?, wikipedia: Bool = true) async -> URL? {
        let key = name + (wikipedia ? "|w" : "")
        if let hit = cache[key] { return hit }
        var found: URL?
        if let espn, await ImageStore.shared.image(espn) != nil { found = espn }
        if found == nil { found = await atpHeadshot(name) }
        if found == nil { found = await sofascoreHeadshot(name) }
        if found == nil, wikipedia {
            for title in [name + " (tennis)", name] {
                if let s = await Wiki.summary(title), let img = s.image,
                   (s.description ?? "").lowercased().contains("tennis") || title.contains("tennis") {
                    found = img
                    break
                }
            }
        }
        cache[key] = found
        return found
    }

    private static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .init(identifier: "en"))
    }

    /// The first search result is only good enough when it's at least the same surname (else it's someone else's photo).
    private static func sameSurname(_ found: String, _ wanted: String) -> Bool {
        let words: (String) -> [String] = { fold($0).split(whereSeparator: { !$0.isLetter }).map(String.init) }
        guard let surname = words(wanted).last else { return false }
        return words(found).contains(surname)
    }

    /// ATP Tour player search -> official headshot.
    static func atpHeadshot(_ name: String) async -> URL? {
        guard let q = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let url = URL(string: "https://www.atptour.com/en/-/ajax/PredictiveContentSearch/GetPlayerResults/\(q)"),
              let d = try? await HTTP.shared.json(url, maxAge: 86_400 * 30) else { return nil }
        let items = d["items"].array.isEmpty ? d["Items"].array : d["items"].array
        guard let hit = items.first(where: { fold(($0["PlayerFirstName"].str + " " + $0["PlayerLastName"].str)) == fold(name) })
                ?? items.first(where: { sameSurname($0["PlayerLastName"].str, name) }),
              let id = (hit["PlayerId"].string ?? hit["playerId"].string)?.lowercased(),
              let img = URL(string: "https://www.atptour.com/-/media/alias/player-headshot/\(id)"),
              await ImageStore.shared.image(img) != nil else { return nil }
        return img
    }

    /// SofaScore player search (tennis) -> player image.
    static func sofascoreHeadshot(_ name: String) async -> URL? {
        guard let q = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let url = URL(string: "https://api.sofascore.com/api/v1/search/all?q=\(q)&page=0"),
              let d = try? await HTTP.shared.json(url, maxAge: 86_400 * 30) else { return nil }
        let players = d["results"].array.filter { $0["type"].str == "player" && $0["entity"]["sport"]["slug"].str == "tennis" }
        let target = fold(name)
        guard let hit = players.first(where: { fold($0["entity"]["name"].str) == target })
                ?? players.first(where: { sameSurname($0["entity"]["name"].str, name) }),
              let id = hit["entity"]["id"].int,
              let img = URL(string: "https://api.sofascore.app/api/v1/player/\(id)/image"),
              await ImageStore.shared.image(img) != nil else { return nil }
        return img
    }
}
