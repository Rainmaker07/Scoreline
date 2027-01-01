import UIKit
import SwiftUI

struct GameDetailView: View {
    @ObservedObject private var spoilers = Spoilers.shared
    let game: Game
    /// True when pushed inside a navigation stack (no close button).
    var embedded = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            if spoilers.hides(game) {
                SpoilerCover(game: game, dismiss: { dismiss() })
            } else if game.league.provider == .openliga {
                Loader(id: game.id,
                       poll: { (g: Game) in gamePoll(g.state, start: g.date, live: 30) },
                       load: { OpenLiga.game(try await OpenLiga.match(game.league, id: game.id), league: game.league) }) { g in
                    OpenLigaGameDetail(game: g, embedded: embedded, dismiss: { dismiss() })
                }
            } else if game.league.source.wholeSchedule {
                Loader(id: game.id,
                       poll: { (d: BBL.GameDetail) in gamePoll(d.game.state, start: d.game.date, live: 20) },
                       load: { try await game.league.boxDetail(game.id) }) { d in
                    BBLGameDetailContent(detail: d, embedded: embedded, dismiss: { dismiss() })
                }
            } else {
                Loader(id: game.id,
                       poll: { (s: J) in
                           let st = statusInfo(s["header"]["competitions"][0]["status"], family: game.league.family)
                           let start = ESPNDate.parse(s["header"]["competitions"][0]["date"].string) ?? game.date
                           return gamePoll(game.isCalledOff ? .post : st.state, start: start, live: 15)
                       },
                       load: { try await ESPN.summary(game.league, id: game.id) }) { summary in
                    GameDetailContent(game: game, summary: summary, embedded: embedded, dismiss: { dismiss() })
                }
            }
        }
        .scrollIndicators(.hidden)
        .background(PageBackground())
        .toolbar(embedded ? .visible : .hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Weather is shown while a game runs, and before it once the forecast reaches the start.
func showsWeather(_ g: Game) -> Bool {
    if g.state == .live { return true }
    return g.state == .pre && !g.isCalledOff && g.date.timeIntervalSinceNow < 10 * 86400
}

/// Header shared by ESPN and BBL games: logos, one-line scores, status.
struct GameHero: View {
    let game: Game
    let left: Side
    let right: Side
    var note: String?
    var embedded = false
    let dismiss: () -> Void

    var body: some View {
        let lc = Color.visibleTint(left.tintHex) ?? Color.white.opacity(0.15)
        let rc = Color.visibleTint(right.tintHex) ?? Color.white.opacity(0.15)
        let ln = Double(left.score ?? "") ?? 0
        let rn = Double(right.score ?? "") ?? 0
        VStack(spacing: 14) {
            if !embedded {
                HStack {
                    Button(action: dismiss) {
                        Image(systemName: "xmark")
                            .font(.scaled(size: 14, weight: .bold))
                            .frame(width: 32, height: 32)
                            .background(.white.opacity(0.18), in: Circle())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Text(game.league.name).font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
                    Spacer()
                    Color.clear.frame(width: 32, height: 32)
                }
            }
            HStack(spacing: 4) {
                heroTeam(left).frame(width: 84)
                Group {
                    if game.state == .pre {
                        Text(left.record ?? "").font(.subheadline).foregroundStyle(.white.opacity(0.7))
                    } else {
                        ScoreText(text: left.score ?? "-", dim: game.state == .post && ln < rn, size: 58)
                    }
                }
                .frame(maxWidth: .infinity)
                .layoutPriority(1)
                VStack(spacing: 3) {
                    if game.isCalledOff {
                        Text(game.statusText).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
                        Text(Fmt.day(game.date)).font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                    } else if game.state == .pre {
                        Text(Fmt.time(game.date)).font(.title3.weight(.bold)).monospacedDigit()
                        // Always one line: "Mi. 25. Nov.", else "Mi. 25.11."
                        ViewThatFits(in: .horizontal) {
                            Text(Fmt.day(game.date)).lineLimit(1)
                            Text(Fmt.numeric(game.date)).lineLimit(1)
                        }
                        .font(.caption).foregroundStyle(.white.opacity(0.75))
                    } else {
                        StatusLine(state: game.state, text: game.statusText)
                    }
                }
                .frame(width: 64)
                Group {
                    if game.state == .pre {
                        Text(right.record ?? "").font(.subheadline).foregroundStyle(.white.opacity(0.7))
                    } else {
                        ScoreText(text: right.score ?? "-", dim: game.state == .post && rn < ln, size: 58)
                    }
                }
                .frame(maxWidth: .infinity)
                .layoutPriority(1)
                heroTeam(right).frame(width: 84)
            }
            if let note, !note.isEmpty {
                Text(note).font(.footnote).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
            }
            HStack(spacing: 8) {
                MatchFollowButton(game: game)
                LiveActivityButton(game: game)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, embedded ? 8 : 30)
        .padding(.bottom, 22)
        // Team colours fade into the page colour, with soft top and bottom edges.
        .background(
            LinearGradient(colors: [lc.opacity(0.6), .clear, rc.opacity(0.6)], startPoint: .leading, endPoint: .trailing)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.25),
                                             .init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .padding(.top, -60)
                .ignoresSafeArea(edges: .top)
        )
    }

    private func heroTeam(_ s: Side) -> some View {
        TeamLink(leagueId: game.leagueId, teamId: s.id, name: s.name, abbr: s.abbr, logo: s.logo) {
            VStack(spacing: 6) {
                LogoView(url: s.logo, fallback: s.abbr, size: 64)
                Text(s.short).font(.scaled(size: 15, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                if game.state != .pre, let r = s.record, !r.isEmpty {
                    Text(r).font(.caption).foregroundStyle(.white.opacity(0.7))
                }
            }
        }
    }
}

enum DetailTab: String, CaseIterable {
    case summary = "Summary", events = "Events", lineups = "Lineups", box = "Box Score", stats = "Stats"
    case preview = "Preview", plays = "Plays"
}

struct DetailTabs: View {
    let tabs: [DetailTab]
    @Binding var selection: DetailTab
    var body: some View {
        Picker("", selection: $selection) {
            ForEach(tabs, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
    }
}

struct GameDetailContent: View {
    let game: Game
    let summary: J
    var embedded = false
    let dismiss: () -> Void
    // Normally nil (default tab); the screenshot build can preselect one.
    @State private var tab: DetailTab? = UserDefaults.standard.string(forKey: "shotGameTab").flatMap(DetailTab.init(rawValue:))

    private var league: League { game.league }
    private var comp: J { summary["header"]["competitions"][0] }

    private var sides: (home: Side, away: Side) {
        let cs = comp["competitors"].array
        guard cs.count == 2 else { return (game.home, game.away) }
        var h = ESPN.side(cs.first { $0["homeAway"].str == "home" } ?? cs[0])
        var a = ESPN.side(cs.first { $0["homeAway"].str == "away" } ?? cs[1])
        if h.logo == nil { h.logo = game.home.logo }
        if a.logo == nil { a.logo = game.away.logo }
        if h.color == nil { h.color = game.home.color }
        if a.color == nil { a.color = game.away.color }
        // Postseason: show the series record (4-1) instead of the regular season.
        if let ps = playoffSeries {
            let wins = Dictionary(ps["competitors"].array.map { ($0["id"].str, $0["wins"].int ?? 0) }, uniquingKeysWith: { a, _ in a })
            if let hw = wins[h.id], let aw = wins[a.id] { h.record = "\(hw)-\(aw)"; a.record = "\(aw)-\(hw)" }
        }
        return (h, a)
    }

    /// The playoff series this game belongs to (MLB / NBA postseason).
    private var playoffSeries: J? {
        comp["series"].array.first { $0["type"].str == "playoff" }
    }

    /// "World Series - Game 5 · MIL wins series 4-1"
    private var seriesNote: String? {
        let headline = game.note ?? summary["header"]["gameNote"].string
        let series = playoffSeries?["summary"].string ?? comp["series"]["summary"].string
        let parts = [headline, series].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var live: Game {
        var g = game
        let s = sides
        g.home = s.home
        g.away = s.away
        // A game opened from a link doesn't know its start yet.
        if let start = ESPNDate.parse(comp["date"].string) { g.date = start }
        if comp["status"].exists {
            let st = statusInfo(comp["status"], family: league.family)
            g.state = st.state
            g.statusText = st.text
        }
        return g
    }

    var body: some View {
        let g = live
        let left = g.ordered.left
        let right = g.ordered.right
        let soccer = league.family == .soccer
        let rugby = league.family == .rugby
        // Before kick-off: a preview; during and after: play-by-play for NBA/MLB.
        let pre = g.state == .pre
        let hasPlays = league.family == .basketball || league.family == .baseball
        let tabs: [DetailTab] = rugby ? (pre ? [.preview, .lineups] : [.events, .lineups])
            : soccer ? (pre ? [.preview, .lineups] : [.events, .lineups, .stats])
            : (pre ? [.preview, .summary] : hasPlays ? [.summary, .plays, .box, .stats] : [.summary, .box, .stats])
        let current = tab ?? tabs[0]
        VStack(spacing: 14) {
            GameHero(game: g, left: left, right: right, note: seriesNote,
                     embedded: embedded, dismiss: dismiss)
            Group {
                if let place = WeatherPlace.espn(league, summary: summary), showsWeather(g) {
                    WeatherCard(place: place, start: g.date, live: g.state == .live,
                                label: league.family == .baseball ? "at first pitch" : "at kick-off")
                }
                DetailTabs(tabs: tabs, selection: Binding(get: { current }, set: { tab = $0 }))
                switch current {
                case .preview:
                    PreviewSection(league: league, summary: summary, left: left, right: right, game: g)
                    GameInfoCard(summary: summary)
                case .plays:
                    PlaysSection(league: league, summary: summary, left: left, right: right)
                case .events where rugby:
                    RugbyEventsCard(game: game, summary: summary, homeId: g.home.id)
                    GameInfoCard(summary: summary)
                case .lineups where rugby:
                    RugbyLineupsCard(summary: summary, left: left, right: right)
                case .events:
                    HighlightsCard(videos: News.videos(summary))
                    TimelineCard(league: league, summary: summary, homeId: g.home.id)
                    if summary["keyEvents"].array.isEmpty && g.state == .pre {
                        MessageCard(text: "Goals, cards and substitutions appear here once the match starts.")
                    }
                    GameInfoCard(summary: summary)
                case .lineups:
                    LineupsCard(league: league, summary: summary, left: left, right: right, home: g.home, away: g.away)
                case .summary:
                    HighlightsCard(videos: News.videos(summary))
                    LineScoreCard(league: league, left: left, right: right, comp: comp, hitsErrors: true)
                    if league.family == .baseball { MLBSummaryCards(league: league, game: g, comp: comp) }
                    if league.family == .basketball { GameLeadersCard(league: league, summary: summary, left: left, right: right) }
                    GameInfoCard(summary: summary)
                case .box:
                    BoxScoreCards(league: league, summary: summary, side: left)
                    BoxScoreCards(league: league, summary: summary, side: right)
                    if summary["boxscore"]["players"].array.isEmpty {
                        MessageCard(text: "The box score appears once the game starts.")
                    }
                case .stats:
                    // Football: xG and momentum first, then ESPN's team stats.
                    if soccer {
                        MatchStatsSection(game: g, homeColor: g.home.color, awayColor: g.away.color,
                                           homeAlt: g.home.altColor, awayAlt: g.away.altColor)
                    }
                    TeamStatsCard(league: league, summary: summary, left: left, right: right)
                    if summary["boxscore"]["teams"].array.allSatisfy({ !$0["statistics"].exists || $0["statistics"].array.isEmpty }) {
                        MessageCard(text: "Team stats appear once the game starts.")
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 40)
    }
}

/// Basketball Bundesliga game page.
struct BBLGameDetailContent: View {
    let detail: BBL.GameDetail
    var embedded = false
    let dismiss: () -> Void
    @State private var tab: DetailTab = .summary

    var body: some View {
        let g = detail.game
        let left = g.away
        let right = g.home
        let league = g.league
        VStack(spacing: 14) {
            GameHero(game: g, left: left, right: right, note: g.note, embedded: embedded, dismiss: dismiss)
            Group {
                if g.state != .pre && !detail.box.isEmpty {
                    DetailTabs(tabs: detail.plays.isEmpty ? [.summary, .box, .stats] : [.summary, .plays, .box, .stats], selection: $tab)
                }
                if tab == .plays {
                    PlaysSection(league: league, left: left, right: right, plays: detail.plays, points: detail.winProb,
                                 live: g.state == .live, estimated: true)
                }
                if tab == .summary {
                    LineScoreCard(league: league, left: left, right: right, comp: J(nil), hitsErrors: false)
                }
                if tab == .stats, let lm = detail.teamStats[left.id], let rm = detail.teamStats[right.id] {
                    TeamStatsBars(league: league, left: left, right: right, lm: lm, rm: rm)
                }
                if tab == .summary && !detail.box.isEmpty {
                    BBLLeadersCard(detail: detail, left: left, right: right)
                }
                if tab == .box { ForEach([left, right], id: \.id) { side in
                    if let players = detail.box[side.id], !players.isEmpty {
                        let order = BoxScoreCards.order(BBL.boxLabels, preferred: ["MIN", "PTS", "REB", "AST", "FG", "3PT", "+/-", "EFF", "FT", "STL", "BLK", "TO", "PF"])
                        let pick: ([String]) -> [String] = { row in order.map { $0 < row.count ? row[$0] : "" } }
                        BoxTable(
                            title: side.short + (detail.coaches[side.id].map { " · Coach \($0)" } ?? ""),
                            logo: side.logo, abbr: side.abbr,
                            labels: pick(BBL.boxLabels),
                            rows: players.map { p in
                                BoxRow(id: p.id, name: p.name, sub: p.position.isEmpty ? "#\(p.number)" : p.position,
                                       bench: !p.starter, stats: p.played ? pick(p.stats) : [],
                                       note: p.played ? nil : "DNP",
                                       route: .player(leagueId: g.leagueId, playerId: p.id), headshot: p.headshot)
                            },
                            totals: []
                        )
                    }
                } }
                if tab == .summary && !detail.info.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        CardTitle("Game Info")
                        ForEach(detail.info, id: \.label) { row in
                            HStack(alignment: .top) {
                                Text(row.label).foregroundStyle(Theme.secondary)
                                Spacer()
                                Text(row.value).multilineTextAlignment(.trailing)
                            }
                            .font(.subheadline)
                            .padding(.vertical, 7)
                            .overlay(alignment: .top) { Divider().overlay(Theme.separator) }
                        }
                    }
                    .card()
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 40)
    }
}

// MARK: - Line score

/// Scoring by period. Fills the card's width; only scrolls sideways when even
/// the compact version doesn't fit (e.g. extra innings).
struct LineScoreCard: View {
    let league: League
    let left: Side
    let right: Side
    let comp: J
    var hitsErrors = true

    private func raw(_ s: Side) -> J {
        comp["competitors"].array.first { $0["team"]["id"].str == s.id } ?? J(nil)
    }

    private func he(_ s: Side) -> (String, String) {
        let c = raw(s)
        let ls = c["linescores"].array
        let h = c["hits"].string ?? String(ls.reduce(0) { $0 + ($1["hits"].int ?? 0) })
        let e = c["errors"].string ?? String(ls.reduce(0) { $0 + ($1["errors"].int ?? 0) })
        return (h, e)
    }

    private func label(_ i: Int) -> String {
        if league.family == .basketball && i >= 4 { return i == 4 ? "OT" : "OT\(i - 3)" }
        return "\(i + 1)"
    }

    var body: some View {
        let isBase = league.family == .baseball && hitsErrors
        let n = max(left.linescores.count, right.linescores.count, league.family == .baseball ? 9 : 4)
        if !left.linescores.isEmpty || !right.linescores.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(isBase ? "Line Score" : "Scoring")
                ViewThatFits(in: .horizontal) {
                    table(n: n, isBase: isBase, cell: isBase ? 21 : 30)
                    ScrollView(.horizontal, showsIndicators: false) { table(n: n, isBase: isBase, cell: 24, flexible: false) }
                }
            }
            .card()
        }
    }

    private func table(n: Int, isBase: Bool, cell: CGFloat, flexible: Bool = true) -> some View {
        let font: Font = isBase ? .footnote : .subheadline
        return VStack(spacing: 10) {
            HStack(spacing: 0) {
                Color.clear.frame(width: isBase ? 52 : 58, height: 1)
                ForEach(0..<n, id: \.self) { i in cellText(label(i), width: cell, flexible: flexible) }
                cellText(isBase ? "R" : "T", width: cell + 6, flexible: flexible)
                if isBase {
                    cellText("H", width: cell, flexible: flexible)
                    cellText("E", width: cell, flexible: flexible)
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.secondary)
            ForEach([left, right], id: \.id) { s in
                let x = he(s)
                HStack(spacing: 0) {
                    HStack(spacing: 6) {
                        LogoView(url: s.logo, fallback: s.abbr, size: 20)
                        Text(s.abbr).fontWeight(.bold).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(width: isBase ? 52 : 58, alignment: .leading)
                    ForEach(0..<n, id: \.self) { i in
                        cellText(i < s.linescores.count ? s.linescores[i] : "", width: cell, flexible: flexible)
                    }
                    cellText(s.score ?? "", width: cell + 6, flexible: flexible).fontWeight(.heavy)
                    if isBase {
                        cellText(x.0, width: cell, flexible: flexible)
                        cellText(x.1, width: cell, flexible: flexible)
                    }
                }
                .font(font)
                .monospacedDigit()
            }
        }
    }

    @ViewBuilder private func cellText(_ t: String, width: CGFloat, flexible: Bool) -> some View {
        if flexible {
            Text(t).lineLimit(1).frame(minWidth: width, maxWidth: .infinity)
        } else {
            Text(t).lineLimit(1).frame(width: width)
        }
    }
}

// MARK: - Team stats

struct StatPick {
    let key: String
    let label: String
    var pct = false
}

let statPicks: [Family: [StatPick]] = [
    .soccer: [
        StatPick(key: "possessionPct", label: "Possession", pct: true),
        StatPick(key: "totalShots", label: "Shots"),
        StatPick(key: "shotsOnTarget", label: "Shots on Target"),
        StatPick(key: "wonCorners", label: "Corners"),
        StatPick(key: "totalPasses", label: "Passes"),
        StatPick(key: "passPct", label: "Pass Accuracy", pct: true),
        StatPick(key: "totalCrosses", label: "Crosses"),
        StatPick(key: "totalTackles", label: "Tackles"),
        StatPick(key: "interceptions", label: "Interceptions"),
        StatPick(key: "totalClearance", label: "Clearances"),
        StatPick(key: "saves", label: "Saves"),
        StatPick(key: "foulsCommitted", label: "Fouls"),
        StatPick(key: "offsides", label: "Offsides"),
        StatPick(key: "yellowCards", label: "Yellow Cards"),
        StatPick(key: "redCards", label: "Red Cards"),
    ],
    .basketball: [
        StatPick(key: "fieldGoalPct", label: "Field Goal %", pct: true),
        StatPick(key: "threePointFieldGoalPct", label: "3-Point %", pct: true),
        StatPick(key: "freeThrowPct", label: "Free Throw %", pct: true),
        StatPick(key: "totalRebounds", label: "Rebounds"),
        StatPick(key: "offensiveRebounds", label: "Offensive Rebounds"),
        StatPick(key: "assists", label: "Assists"),
        StatPick(key: "steals", label: "Steals"),
        StatPick(key: "blocks", label: "Blocks"),
        StatPick(key: "turnovers", label: "Turnovers"),
        StatPick(key: "pointsInPaint", label: "Points in Paint"),
        StatPick(key: "fastBreakPoints", label: "Fast Break Points"),
        StatPick(key: "turnoverPoints", label: "Points off Turnovers"),
        StatPick(key: "largestLead", label: "Largest Lead"),
        StatPick(key: "fouls", label: "Fouls"),
    ],
    .baseball: [
        StatPick(key: "hits", label: "Hits"),
        StatPick(key: "homeRuns", label: "Home Runs"),
        StatPick(key: "RBIs", label: "RBIs"),
        StatPick(key: "walks", label: "Walks"),
        StatPick(key: "strikeouts", label: "Strikeouts"),
        StatPick(key: "stolenBases", label: "Stolen Bases"),
        StatPick(key: "leftOnBase", label: "Left on Base"),
    ],
]

func teamStatMap(_ t: J) -> [String: String] {
    var m: [String: String] = [:]
    for s in t["statistics"].array {
        if s["stats"].exists {
            if s["name"].str == "batting" { for x in s["stats"].array { m[x["name"].str] = x["displayValue"].str } }
        } else {
            m[s["name"].str] = s["displayValue"].str
        }
    }
    return m
}

struct TeamStatsCard: View {
    let league: League
    let summary: J
    let left: Side
    let right: Side

    var body: some View {
        let teams = summary["boxscore"]["teams"].array
        let lt = teams.first { $0["team"]["id"].str == left.id }
        let rt = teams.first { $0["team"]["id"].str == right.id }
        if let lt, let rt {
            TeamStatsBars(league: league, left: left, right: right, lm: teamStatMap(lt), rm: teamStatMap(rt))
        }
    }
}

struct TeamStatsBars: View {
    let league: League
    let left: Side
    let right: Side
    let lm: [String: String]
    let rm: [String: String]

    var body: some View {
        let extra: [StatPick] = league.source.wholeSchedule ? [StatPick(key: "efficiency", label: "Efficiency")] : []
        let picks = ((statPicks[league.family] ?? []) + extra).filter { lm[$0.key] != nil && rm[$0.key] != nil }
        let lc = Color.visibleTint(left.tintHex) ?? .white
        let rc0 = Color.visibleTint(right.tintHex) ?? Color(white: 0.6)
        let rc = left.tintHex == right.tintHex ? Color(white: 0.6) : rc0
        if !picks.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(left.abbr)
                    Spacer()
                    Text("TEAM STATS")
                    Spacer()
                    Text(right.abbr)
                }
                .font(.footnote.weight(.bold))
                .foregroundStyle(Theme.secondary)
                ForEach(picks, id: \.key) { p in
                    StatBar(label: p.label, left: lm[p.key]!, right: rm[p.key]!, lc: lc, rc: rc, pct: p.pct)
                }
            }
            .card()
        }
    }
}

struct StatBar: View {
    let label: String
    let left: String
    let right: String
    let lc: Color
    let rc: Color
    var pct = false

    private func num(_ s: String) -> Double { Double(s.replacingOccurrences(of: "%", with: "")) ?? 0 }

    private func display(_ s: String, _ v: Double) -> String {
        guard pct else { return s }
        if v <= 1, v > 0, !s.contains("%"), num(left) <= 1, num(right) <= 1 { return "\(Int((v * 100).rounded()))%" }
        return s.contains("%") ? s : "\(s)%"
    }

    var body: some View {
        let a = num(left), b = num(right)
        let total = max(a + b, 0.0001)
        VStack(spacing: 6) {
            HStack {
                Text(display(left, a)).opacity(a >= b ? 1 : 0.6)
                Spacer()
                Text(label).font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondary)
                Spacer()
                Text(display(right, b)).opacity(b >= a ? 1 : 0.6)
            }
            .font(.scaled(size: 15, weight: .bold))
            .monospacedDigit()
            GeometryReader { geo in
                let half = (geo.size.width - 4) / 2
                HStack(spacing: 4) {
                    HStack { Spacer(minLength: 0); Capsule().fill(a >= b ? lc : Color(white: 0.28)).frame(width: half * a / total * 2 > half ? half : half * a / total * 2) }
                        .frame(width: half)
                    HStack { Capsule().fill(b >= a ? rc : Color(white: 0.28)).frame(width: half * b / total * 2 > half ? half : half * b / total * 2); Spacer(minLength: 0) }
                        .frame(width: half)
                }
            }
            .frame(height: 6)
        }
    }
}

// MARK: - Box score
