import UIKit
import SwiftUI

struct GameDetailView: View {
    let game: Game
    /// True when pushed inside a navigation stack (no close button).
    var embedded = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            if game.league.provider == .openliga {
                Loader(id: game.id,
                       poll: { (g: Game) in gamePoll(g.state, start: g.date, live: 30) },
                       load: { OpenLiga.game(try await OpenLiga.match(game.league, id: game.id), league: game.league) }) { g in
                    OpenLigaGameDetail(game: g, embedded: embedded, dismiss: { dismiss() })
                }
            } else if game.league.provider == .bbl {
                Loader(id: game.id,
                       poll: { (d: BBL.GameDetail) in gamePoll(d.game.state, start: d.game.date, live: 20) },
                       load: { try await BBL.gameDetail(game.id) }) { d in
                    BBLGameDetailContent(detail: d, embedded: embedded, dismiss: { dismiss() })
                }
            } else {
                Loader(id: game.id,
                       poll: { (s: J) in
                           let st = statusInfo(s["header"]["competitions"][0]["status"], family: game.league.family)
                           return gamePoll(game.isCalledOff ? .post : st.state, start: game.date, live: 15)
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
private func showsWeather(_ g: Game) -> Bool {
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
                            .font(.system(size: 14, weight: .bold))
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
                    if game.state == .pre {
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
            LiveActivityButton(game: game)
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
                Text(s.short).font(.system(size: 15, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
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

private struct GameDetailContent: View {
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
                    // Football: FotMob's xG, momentum and shot map first, then ESPN's team stats.
                    if soccer {
                        FotMobStatsSection(game: g, homeColor: g.home.color, awayColor: g.away.color,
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
private struct BBLGameDetailContent: View {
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
                if g.state != .pre {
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
                if tab == .summary {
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
                                       route: .player(leagueId: "bbl", playerId: p.id), headshot: p.headshot)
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
private struct LineScoreCard: View {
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

private struct StatPick {
    let key: String
    let label: String
    var pct = false
}

private let statPicks: [Family: [StatPick]] = [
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

private func teamStatMap(_ t: J) -> [String: String] {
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

private struct TeamStatsCard: View {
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
        let extra: [StatPick] = league.provider == .bbl ? [StatPick(key: "efficiency", label: "Efficiency")] : []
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
            .font(.system(size: 15, weight: .bold))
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

struct BoxScoreCards: View {
    let league: League
    let summary: J
    let side: Side

    /// Most useful columns first; the rest follow in ESPN's order (swipe sideways).
    private static let preferred: [String: [String]] = [
        "basketball": ["MIN", "PTS", "REB", "AST", "FG", "3PT", "+/-", "FT", "STL", "BLK", "TO", "PF", "OREB", "DREB"],
        "batting": ["AB", "R", "H", "RBI", "BB", "K", "AVG", "HR", "OBP", "SLG"],
        "pitching": ["IP", "H", "R", "ER", "BB", "K", "HR", "ERA", "PC-ST"],
    ]
    private static let dropped: Set<String> = ["H-AB"]
    private static let leaderColumns: [String: Set<String>] = [
        "basketball": ["PTS", "REB", "AST"], "batting": ["H", "RBI", "HR"], "pitching": ["K"],
    ]

    var body: some View {
        let p = summary["boxscore"]["players"].array.first { $0["team"]["id"].str == side.id }
        if let p {
            ForEach(Array(p["statistics"].array.enumerated()), id: \.offset) { _, grp in
                let athletes = grp["athletes"].array
                if !athletes.isEmpty {
                    let kind = league.family == .basketball ? "basketball" : (grp["type"].str.lowercased().contains("pitch") ? "pitching" : "batting")
                    let labels = grp["labels"].array.map(\.str)
                    let order = Self.order(labels, preferred: Self.preferred[kind] ?? [])
                    let pick: ([String]) -> [String] = { row in order.map { $0 < row.count ? row[$0] : "" } }
                    let sections: (String, String) = kind == "pitching" ? ("Starter", "Bullpen")
                        : kind == "batting" ? ("Lineup", "Substitutes") : ("Starters", "Bench")
                    BoxTable(
                        title: side.short + (league.family == .baseball ? " · \(kind.capitalized)" : ""),
                        logo: side.logo, abbr: side.abbr,
                        labels: pick(labels),
                        rows: athletes.map { a in
                            let stats = a["stats"].array.map(\.str)
                            let dnp = stats.isEmpty || a["didNotPlay"].bool == true
                            return BoxRow(
                                id: a["athlete"]["id"].str,
                                name: a["athlete"]["shortName"].string ?? a["athlete"]["displayName"].str,
                                sub: a["athlete"]["position"]["abbreviation"].string ?? a["position"]["abbreviation"].str,
                                bench: a["starter"].bool == false,
                                stats: dnp ? [] : pick(stats),
                                note: dnp ? Self.dnpText(a["reason"].string) : nil,
                                route: .player(leagueId: league.id, playerId: a["athlete"]["id"].str),
                                headshot: a["athlete"]["headshot"]["href"].url
                            )
                        },
                        totals: grp["totals"].array.isEmpty ? [] : pick(Self.alignTotals(grp["totals"].array.map(\.str), labels: labels)),
                        sectionTitles: sections,
                        leaderColumns: Self.leaderColumns[kind] ?? []
                    )
                }
            }
        }
    }

    static func order(_ labels: [String], preferred: [String]) -> [Int] {
        var out = preferred.compactMap { labels.firstIndex(of: $0) }
        for i in labels.indices where !out.contains(i) && !dropped.contains(labels[i]) { out.append(i) }
        return out
    }

    /// ESPN's team totals sometimes leave out the minutes column: pad so values line up.
    static func alignTotals(_ totals: [String], labels: [String]) -> [String] {
        guard totals.count < labels.count else { return totals }
        return Array(repeating: "", count: labels.count - totals.count) + totals
    }

    static func dnpText(_ reason: String?) -> String {
        guard let r = reason?.trimmingCharacters(in: .whitespaces), !r.isEmpty else { return "DNP" }
        return "DNP · " + r.lowercased().capitalized(with: Locale(identifier: "en"))
            .replacingOccurrences(of: "Coach'S", with: "Coach's")
    }
}

struct BoxRow: Identifiable {
    let id: String
    let name: String
    let sub: String
    let bench: Bool
    let stats: [String]
    var note: String? = nil
    let route: Route?
    var headshot: URL? = nil
}

/// Player stat table: starters and bench sections, names pinned on the left with
/// position, stats scroll sideways; players who didn't play are listed compactly.
struct BoxTable: View {
    let title: String
    let logo: URL?
    let abbr: String
    let labels: [String]
    let rows: [BoxRow]
    let totals: [String]
    var sectionTitles: (String, String) = ("Starters", "Bench")
    var leaderColumns: Set<String> = ["PTS", "REB", "AST"]

    private let rowHeight: CGFloat = 32
    private let headerHeight: CGFloat = 26

    private enum Line: Identifiable {
        case header(String)
        case player(BoxRow, shaded: Bool)
        var id: String {
            switch self {
            case .header(let t): return "h-" + t
            case .player(let r, _): return r.id
            }
        }
    }

    private var played: [BoxRow] { rows.filter { $0.note == nil } }
    private var dnp: [BoxRow] { rows.filter { $0.note != nil } }

    /// Starters, then bench; the grey/black shading runs on across both sections.
    private var lines: [Line] {
        let starters = played.filter { !$0.bench }
        let bench = played.filter(\.bench)
        var out: [Line] = []
        let sectioned = !starters.isEmpty && !bench.isEmpty
        var n = 0
        if sectioned { out.append(.header(sectionTitles.0)) }
        for r in starters { out.append(.player(r, shaded: n % 2 == 1)); n += 1 }
        if sectioned { out.append(.header(sectionTitles.1)) }
        for r in bench { out.append(.player(r, shaded: n % 2 == 1)); n += 1 }
        return out
    }

    /// Highest value per leader column (bolded in the table).
    private var maxima: [Int: Double] {
        var out: [Int: Double] = [:]
        for (i, l) in labels.enumerated() where leaderColumns.contains(l) {
            let best = played.compactMap { i < $0.stats.count ? Double($0.stats[i]) : nil }.max() ?? 0
            if best > 0 { out[i] = best }
        }
        return out
    }

    /// One fixed width per column (from its widest value, bold totals included), so every
    /// row, the header and the team row line up exactly.
    private var widths: [CGFloat] {
        let font = UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .bold)
        func w(_ t: String) -> CGFloat { (t as NSString).size(withAttributes: [.font: font]).width }
        return labels.indices.map { i in
            let values = [labels[i]] + played.map { i < $0.stats.count ? $0.stats[i] : "" } + [i < totals.count ? totals[i] : ""]
            return max(30, (values.map(w).max() ?? 0) + 10)
        }
    }

    private var hasPhotos: Bool { rows.contains { $0.headshot != nil } }
    private var minNameWidth: CGFloat { hasPhotos ? 140 : 118 }
    /// Measured width of the table (inside the card).
    @State private var available: CGFloat = 0
    @State private var firstColumn: Int? = 0

    /// How many leading columns fit completely next to the names.
    private func shownColumns(_ widths: [CGFloat]) -> Int {
        let space = (available > 0 ? available : UIScreen.main.bounds.width - 64) - minNameWidth
        var sum: CGFloat = 0, n = 0
        for w in widths { if sum + w > space { break }; sum += w; n += 1 }
        return max(1, n)
    }

    /// The stats viewport is exactly as wide as the whole columns it shows; the names get the rest.
    private func statsWidth(_ widths: [CGFloat]) -> CGFloat {
        widths.prefix(shownColumns(widths)).reduce(0, +)
    }
    private func nameWidth(_ widths: [CGFloat]) -> CGFloat {
        max(minNameWidth, (available > 0 ? available : UIScreen.main.bounds.width - 64) - statsWidth(widths))
    }
    private func fittedWidths(_ widths: [CGFloat]) -> [CGFloat] { widths }

    var body: some View {
        let lines = self.lines
        let maxima = self.maxima
        let widths = self.widths
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                LogoView(url: logo, fallback: abbr, size: 20)
                CardTitle(title)
            }
            HStack(alignment: .top, spacing: 0) {
                // Names column (tappable)
                VStack(alignment: .leading, spacing: 0) {
                    Text("").frame(height: 22)
                    ForEach(lines) { line in
                        switch line {
                        case .header(let t):
                            sectionHeader(t)
                        case .player(let r, _):
                            nameCell(r).frame(height: rowHeight, alignment: .leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if !totals.isEmpty {
                        Text("Team").font(.footnote.weight(.bold))
                            .frame(height: rowHeight, alignment: .leading)
                    }
                }
                .frame(width: nameWidth(widths), alignment: .leading)
                // Stats: one column per stat, snapping column by column. The first view shows only
                // whole columns, stretched to fill the space exactly.
                let fitted = fittedWidths(widths)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(Array(labels.enumerated()), id: \.offset) { i, label in
                            let w = fitted[i]
                            VStack(alignment: .trailing, spacing: 0) {
                                cell(label, width: w)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Theme.secondary)
                                    .frame(height: 22)
                                ForEach(lines) { line in
                                    switch line {
                                    case .header:
                                        Color.clear.frame(width: w, height: headerHeight)
                                    case .player(let r, _):
                                        let v = i < r.stats.count ? r.stats[i] : ""
                                        cell(v, width: w, bold: maxima[i].map { Double(v) == $0 } ?? false)
                                            .font(.footnote)
                                            .frame(height: rowHeight)
                                    }
                                }
                                if !totals.isEmpty {
                                    cell(i < totals.count ? totals[i] : "", width: w)
                                        .font(.footnote.weight(.bold))
                                        .frame(height: rowHeight)
                                }
                            }
                            .id(i)
                        }
                    }
                    .scrollTargetLayout()
                    .monospacedDigit()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $firstColumn, anchor: .leading)
                .frame(width: statsWidth(widths))
                .overlay(alignment: .topTrailing) {
                    if fitted.count > shownColumns(widths) {
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Theme.tertiary).frame(height: 22).offset(x: 8)
                    }
                }
            }
            // Full-width shading bands behind every other player row.
            .background(alignment: .top) {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 22)
                    ForEach(lines) { line in
                        switch line {
                        case .header: Color.clear.frame(height: headerHeight)
                        case .player(_, let shaded):
                            (shaded ? Color.white.opacity(0.05) : Color.clear)
                                .frame(height: rowHeight)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }
                }
                .padding(.horizontal, -6)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
            if let pct = shootingLine {
                Text(pct).font(.caption).foregroundStyle(Theme.secondary).monospacedDigit()
            }
            if !dnp.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Divider().overlay(Theme.separator).padding(.vertical, 4)
                    ForEach(dnp) { r in
                        HStack(spacing: 6) {
                            Text(r.name).font(.caption.weight(.semibold))
                            Text(r.note ?? "").font(.caption).foregroundStyle(Theme.tertiary).lineLimit(1)
                        }
                        .foregroundStyle(Theme.secondary)
                    }
                }
            }
        }
        .card()
    }

    /// "FG 48.1% · 3PT 38.5% · FT 80.0%" from the team totals.
    private var shootingLine: String? {
        let parts: [String] = ["FG", "3PT", "FT"].compactMap { key in
            guard let i = labels.firstIndex(of: key), i < totals.count else { return nil }
            let n = totals[i].split(separator: "-").compactMap { Double($0) }
            guard n.count == 2, n[1] > 0 else { return nil }
            return String(format: "%@ %.1f%%", key, n[0] / n[1] * 100)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func sectionHeader(_ t: String) -> some View {
        Text(t.uppercased())
            .font(.caption2.weight(.bold)).foregroundStyle(Theme.secondary)
            .frame(height: headerHeight, alignment: .bottomLeading)
            .padding(.bottom, 2)
    }

    private func cell(_ t: String, width: CGFloat, bold: Bool = false) -> some View {
        Text(t).lineLimit(1)
            .fontWeight(bold ? .heavy : nil)
            .frame(width: width, alignment: .trailing)
    }

    @ViewBuilder private func nameCell(_ r: BoxRow) -> some View {
        let label = HStack(spacing: 6) {
            if hasPhotos {
                CachedImage(url: r.headshot) { img in img.resizable().scaledToFill() } placeholder: { Theme.card2 }
                    .frame(width: 22, height: 22).background(Theme.card2).clipShape(Circle())
            }
            Text(r.name).lineLimit(1).minimumScaleFactor(0.75)
            if !r.sub.isEmpty {
                Text(r.sub).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.secondary)
            }
        }
        .font(.footnote.weight(.medium))
        if let route = r.route {
            NavigationLink(value: route) { label }.buttonStyle(.plain)
        } else {
            label
        }
    }
}

// MARK: - Leaders / decisions

/// BBL game leaders (points, rebounds, assists) from the box score; before tip-off,
/// each team's season leaders from the BBL statistics page.
private struct BBLLeadersCard: View {
    let detail: BBL.GameDetail
    let left: Side
    let right: Side

    private struct Leader { let id: String; let name: String; let position: String; let photo: URL?; let value: String }
    private static let cats: [(label: String, index: Int, season: String)] = [
        ("Points", 1, "pointsPerGame"), ("Rebounds", 5, "totalReboundsPerGame"), ("Assists", 6, "assistsPerGame"),
    ]

    private func gameLeader(_ teamId: String, _ idx: Int) -> Leader? {
        let players = (detail.box[teamId] ?? []).filter(\.played)
        guard let best = players.max(by: { (Int($0.stats[idx]) ?? 0) < (Int($1.stats[idx]) ?? 0) }),
              (Int(best.stats[idx]) ?? 0) > 0 else { return nil }
        return Leader(id: best.id, name: best.name, position: best.position, photo: best.headshot, value: best.stats[idx])
    }

    var body: some View {
        let started = detail.game.state != .pre && !(detail.box[left.id] ?? []).filter(\.played).isEmpty
        if started {
            card(title: "Game Leaders", rows: Self.cats.map { c in (c.label, gameLeader(left.id, c.index), gameLeader(right.id, c.index)) })
        } else {
            Loader(id: "bbl-season-leaders", load: { try await BBL.seasonPlayerRows() }) { rows in
                card(title: "Season Leaders", rows: Self.cats.map { c in
                    (c.label + " per game", seasonLeader(rows, side: left, key: c.season), seasonLeader(rows, side: right, key: c.season))
                })
            }
        }
    }

    private func seasonLeader(_ rows: [J], side: Side, key: String) -> Leader? {
        let mine = rows.filter { r in
            let t = r["seasonTeam"]
            return t["id"].str == side.id || t["teamId"].str == side.id
                || FotMobMatch.sameTeam(t["name"].str, side.name)
        }
        guard let best = mine.max(by: { ($0[key].double ?? 0) < ($1[key].double ?? 0) }) else { return nil }
        let p = best["seasonPlayer"]
        return Leader(id: p["playerId"].string ?? p["id"].str,
                      name: "\(p["firstName"].str.prefix(1)). \(p["lastName"].str)",
                      position: p["position"].string.map(BBL.positionShort) ?? "",
                      photo: p["imageUrl"].url, value: String(format: "%.1f", best[key].double ?? 0))
    }

    @ViewBuilder private func card(title: String, rows: [(String, Leader?, Leader?)]) -> some View {
        if rows.contains(where: { $0.1 != nil || $0.2 != nil }) {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title)
                ForEach(rows, id: \.0) { r in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(r.0).font(.caption.weight(.semibold)).foregroundStyle(Theme.secondary)
                        HStack(alignment: .top, spacing: 10) {
                            leader(r.1, trailing: false).frame(maxWidth: .infinity, alignment: .leading)
                            leader(r.2, trailing: true).frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                }
            }
            .card()
        }
    }

    @ViewBuilder private func leader(_ l: Leader?, trailing: Bool) -> some View {
        if let l {
            NavigationLink(value: Route.player(leagueId: "bbl", playerId: l.id)) {
                HStack(spacing: 8) {
                    if !trailing { photo(l) }
                    VStack(alignment: trailing ? .trailing : .leading, spacing: 1) {
                        Text(l.name).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                        if !l.position.isEmpty { Text(l.position).font(.caption2).foregroundStyle(Theme.secondary) }
                        Text(l.value).font(.title3.weight(.heavy)).monospacedDigit()
                    }
                    if trailing { photo(l) }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func photo(_ l: Leader) -> some View {
        CachedImage(url: l.photo) { img in img.resizable().scaledToFill() } placeholder: { Theme.card2 }
            .frame(width: 36, height: 36).background(Theme.card2).clipShape(Circle())
    }
}

private struct GameLeadersCard: View {
    let league: League
    let summary: J
    let left: Side
    let right: Side

    var body: some View {
        let all = summary["leaders"].array
        let l = all.first { $0["team"]["id"].str == left.id }
        let r = all.first { $0["team"]["id"].str == right.id }
        if let l, let r, !l["leaders"].array.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle("Game Leaders")
                ForEach(0..<min(4, l["leaders"].array.count), id: \.self) { i in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(l["leaders"][i]["displayName"].str).font(.caption.weight(.semibold)).foregroundStyle(Theme.secondary)
                        HStack(alignment: .top, spacing: 10) {
                            leader(l["leaders"][i]["leaders"][0], trailing: false).frame(maxWidth: .infinity, alignment: .leading)
                            leader(r["leaders"][i]["leaders"][0], trailing: true).frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                }
            }
            .card()
        }
    }

    @ViewBuilder private func leader(_ x: J, trailing: Bool) -> some View {
        if x.exists {
            NavigationLink(value: Route.player(leagueId: league.id, playerId: x["athlete"]["id"].str)) {
                HStack(spacing: 8) {
                    if !trailing { headshot(x) }
                    VStack(alignment: trailing ? .trailing : .leading, spacing: 1) {
                        Text(x["athlete"]["shortName"].str).font(.subheadline.weight(.bold))
                            .lineLimit(1).minimumScaleFactor(0.7)
                        if let pos = x["athlete"]["position"]["abbreviation"].string {
                            Text(pos).font(.caption2).foregroundStyle(Theme.secondary)
                        }
                        Text(x["displayValue"].str).font(.title3.weight(.heavy)).monospacedDigit()
                    }
                    if trailing { headshot(x) }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func headshot(_ x: J) -> some View {
        CachedImage(url: x["athlete"]["headshot"]["href"].url) { img in img.resizable().scaledToFill() } placeholder: { Theme.card2 }
            .frame(width: 36, height: 36)
            .background(Theme.card2)
            .clipShape(Circle())
    }
}

/// MLB: decisions with the pitchers' record and ERA after the game (and the save), plus
/// the top performers. Both come from ESPN's scoreboard (the game summary lacks them).
private struct MLBSummaryCards: View {
    let league: League
    let game: Game
    let comp: J

    var body: some View {
        Loader(id: "mlb-extra-\(game.id)", load: { () async throws -> J in
            let f = DateFormatter()
            f.dateFormat = "yyyyMMdd"
            f.timeZone = TimeZone(identifier: "America/New_York")
            for d in [game.date, game.date.addingTimeInterval(-86_400)] {
                guard let url = URL(string: "\(ESPN.site)/baseball/mlb/scoreboard?dates=\(f.string(from: d))") else { continue }
                let j = try await HTTP.shared.json(url, maxAge: game.state == .post ? 86_400 : 60,
                                                   notBefore: game.state == .post ? game.date.addingTimeInterval(5 * 3600) : nil)
                if let e = j["events"].array.first(where: { $0["id"].str == game.id }) { return e["competitions"][0] }
            }
            return J(nil)
        }) { sc in
            VStack(spacing: 14) {
                decisions(sc["status"]["featuredAthletes"].array.isEmpty ? comp["status"]["featuredAthletes"].array : sc["status"]["featuredAthletes"].array)
                performers(sc["leaders"].array.first { $0["name"].str == "MLBRating" }?["leaders"].array ?? [])
            }
        }
    }

    private func stat(_ f: J, _ name: String) -> String? {
        f["statistics"].array.first { $0["name"].str == name }?["displayValue"].string
    }

    @ViewBuilder private func decisions(_ fa: [J]) -> some View {
        if !fa.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle("Decisions")
                ForEach(Array(fa.enumerated()), id: \.offset) { _, f in
                    let role = f["name"].str
                    let tag = role == "winningPitcher" ? "W" : role == "losingPitcher" ? "L" : role == "savingPitcher" ? "S" : ""
                    let record: String = {
                        if role == "savingPitcher" { return [stat(f, "saves").map { "\($0) SV" }, stat(f, "ERA").map { "\($0) ERA" }].compactMap { $0 }.joined(separator: ", ") }
                        let wl = [stat(f, "wins"), stat(f, "losses")].compactMap { $0 }.joined(separator: "-")
                        return [wl.isEmpty ? nil : wl, stat(f, "ERA").map { "\($0) ERA" }].compactMap { $0 }.joined(separator: ", ")
                    }()
                    NavigationLink(value: Route.player(leagueId: league.id, playerId: f["athlete"]["id"].str)) {
                        HStack(spacing: 12) {
                            CachedImage(url: f["athlete"]["headshot"].url ?? f["athlete"]["headshot"]["href"].url) { $0.resizable().scaledToFill() } placeholder: { Theme.card2 }
                                .frame(width: 38, height: 38).background(Theme.card2).clipShape(Circle())
                            VStack(alignment: .leading, spacing: 1) {
                                Text(f["athlete"]["displayName"].str).font(.subheadline.weight(.bold))
                                Text(f["displayName"].str + (f["team"]["abbreviation"].string.map { " · \($0)" } ?? ""))
                                    .font(.caption).foregroundStyle(Theme.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(tag).font(.subheadline.weight(.heavy))
                                    .foregroundStyle(tag == "W" ? Theme.win : tag == "L" ? Theme.live : .yellow)
                                Text(record).font(.caption).monospacedDigit().foregroundStyle(Theme.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .card()
        }
    }

    @ViewBuilder private func performers(_ list: [J]) -> some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle("Top performers")
                ForEach(Array(list.prefix(2).enumerated()), id: \.offset) { _, l in
                    let a = l["athlete"]
                    NavigationLink(value: Route.player(leagueId: league.id, playerId: a["id"].str)) {
                        HStack(spacing: 12) {
                            CachedImage(url: a["headshot"].url ?? a["headshot"]["href"].url) { $0.resizable().scaledToFill() } placeholder: { Theme.card2 }
                                .frame(width: 38, height: 38).background(Theme.card2).clipShape(Circle())
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 4) {
                                    Text(a["displayName"].str).font(.subheadline.weight(.bold))
                                    if let pos = a["position"]["abbreviation"].string { Text(pos).font(.caption2).foregroundStyle(Theme.secondary) }
                                }
                                Text(l["displayValue"].str).font(.caption).foregroundStyle(Theme.secondary)
                            }
                            Spacer()
                            let teamId = a["team"]["id"].string ?? l["team"]["id"].str
                            let logo = [game.home, game.away].first { $0.id == teamId }?.logo
                            LogoView(url: logo, fallback: "", size: 22)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .card()
        }
    }
}

private struct DecisionsCard: View {
    let league: League
    let comp: J

    var body: some View {
        let fa = comp["status"]["featuredAthletes"].array
        if !fa.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle("Decisions")
                ForEach(Array(fa.enumerated()), id: \.offset) { _, f in
                    NavigationLink(value: Route.player(leagueId: league.id, playerId: f["athlete"]["id"].str)) {
                    HStack(spacing: 12) {
                        CachedImage(url: f["athlete"]["headshot"]["href"].url) { $0.resizable().scaledToFill() } placeholder: { Theme.card2 }
                            .frame(width: 38, height: 38).clipShape(Circle())
                        VStack(alignment: .leading) {
                            Text(f["athlete"]["displayName"].str).font(.subheadline.weight(.bold))
                            Text("\(f["displayName"].str) · \(f["team"]["name"].str)").font(.caption).foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        Text(f["record"].str).font(.subheadline.weight(.bold))
                    }
                    }
                    .buttonStyle(.plain)
                }
            }
            .card()
        }
    }
}

// MARK: - Rugby

private struct RugbyEventsCard: View {
    let game: Game
    let summary: J
    let homeId: String

    /// From the match page, which stays current; a game opened from a schedule or a link brings none of its own.
    private var events: [ScoringEvent] {
        let fresh = summary["header"]["competitions"][0]["details"].array.map { d in
            let full = d["participants"][0]["athlete"]["displayName"].str
            let parts = full.split(separator: " ", maxSplits: 1).map(String.init)
            let short = parts.count == 2 ? "\(parts[0].prefix(1)). \(parts[1])" : full
            return ScoringEvent(minute: d["clock"]["displayValue"].str, teamId: d["team"]["id"].str,
                                kind: d["type"]["text"].str.capitalized, player: short)
        }
        return fresh.isEmpty ? game.events : fresh
    }

    var body: some View {
        if events.isEmpty {
            MessageCard(text: game.state == .pre ? "Tries, conversions and penalties appear here once the match starts." : "No scoring details available.")
        } else {
            VStack(alignment: .leading, spacing: 0) {
                CardTitle("Scoring")
                ForEach(Array(events.enumerated()), id: \.offset) { i, e in
                    if i > 0 { Divider().overlay(Theme.separator) }
                    let isHome = e.teamId == homeId
                    let content = VStack(alignment: isHome ? .trailing : .leading, spacing: 1) {
                        Text(e.player).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                        Text(e.kind).font(.caption).foregroundStyle(e.kind == "Try" ? Theme.win : Theme.secondary)
                    }
                    HStack {
                        Group { if isHome { content } else { Color.clear } }.frame(maxWidth: .infinity, alignment: .trailing)
                        Text(e.minute).font(.footnote.weight(.bold)).foregroundStyle(Theme.secondary).frame(width: 44)
                        Group { if !isHome { content } else { Color.clear } }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 8)
                }
            }
            .card()
        }
    }
}

private struct RugbyLineupsCard: View {
    let summary: J
    let left: Side
    let right: Side

    var body: some View {
        let rosters = summary["rosters"].array
        let l = rosters.first { $0["team"]["id"].str == left.id }
        let r = rosters.first { $0["team"]["id"].str == right.id }
        if let l, let r, !l["roster"].array.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle("Lineups")
                HStack(alignment: .top, spacing: 14) {
                    column(l, left)
                    column(r, right)
                }
            }
            .card()
        } else {
            MessageCard(text: "Lineups are announced a couple of days before kick-off.")
        }
    }

    private func column(_ r: J, _ s: Side) -> some View {
        let players = r["roster"].array.sorted { (Int($0["jersey"].str) ?? 99) < (Int($1["jersey"].str) ?? 99) }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                LogoView(url: s.logo, fallback: s.abbr, size: 18)
                Text(s.short).font(.subheadline.weight(.bold)).lineLimit(1)
            }
            .padding(.bottom, 6)
            ForEach(Array(players.enumerated()), id: \.offset) { _, p in
                let n = Int(p["jersey"].str) ?? 99
                if n == 16 {
                    Text("REPLACEMENTS").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.secondary).padding(.top, 8)
                }
                NavigationLink(value: Route.player(leagueId: "prem", playerId: p["athlete"]["id"].str)) {
                    HStack(spacing: 6) {
                        Text(p["jersey"].str).foregroundStyle(Theme.secondary).frame(width: 20, alignment: .trailing)
                        Text(p["athlete"]["shortName"].string ?? p["athlete"]["displayName"].str)
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .foregroundStyle(n > 15 ? Theme.secondary : .white)
                    }
                    .font(.caption)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(p["athlete"]["id"].str.isEmpty)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Soccer

private struct TimelineCard: View {
    let league: League
    let summary: J
    let homeId: String

    var body: some View {
        let events = summary["keyEvents"].array.filter { e in
            let t = e["type"]["text"].str.lowercased()
            return e["scoringPlay"].bool == true || t.contains("card") || t.contains("substitution")
        }
        if !events.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                CardTitle("Match Events")
                ForEach(Array(events.enumerated()), id: \.offset) { i, e in
                    if i > 0 { Divider().overlay(Theme.separator) }
                    if let id = e["participants"][0]["athlete"]["id"].string {
                        NavigationLink(value: Route.player(leagueId: league.id, playerId: id)) { row(e) }
                            .buttonStyle(.plain)
                    } else {
                        row(e)
                    }
                }
            }
            .card()
        }
    }

    private static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
    }

    /// Common Spanish and Latin American surnames (accent-free), used to spot double surnames.
    private static let spanishSurnames: Set<String> = [
        "garcia", "gonzalez", "rodriguez", "fernandez", "lopez", "martinez", "sanchez", "perez", "gomez", "martin", "jimenez", "ruiz",
        "hernandez", "diaz", "moreno", "alvarez", "munoz", "romero", "alonso", "gutierrez", "navarro", "torres", "dominguez", "vazquez",
        "ramos", "gil", "ramirez", "serrano", "blanco", "molina", "morales", "suarez", "ortega", "delgado", "castro", "ortiz", "rubio",
        "marin", "sanz", "nunez", "iglesias", "medina", "garrido", "cortes", "castillo", "santos", "lozano", "guerrero", "cano", "prieto",
        "mendez", "cruz", "calvo", "gallego", "vidal", "leon", "herrera", "marquez", "pena", "flores", "cabrera", "campos", "vega",
        "fuentes", "carrasco", "diez", "reyes", "caballero", "nieto", "aguilar", "pascual", "santana", "herrero", "lorenzo", "montero",
        "hidalgo", "gimenez", "ibanez", "ferrer", "duran", "benitez", "mora", "vicente", "vargas", "arias", "carmona", "crespo", "roman",
        "pastor", "soto", "saez", "velasco", "moya", "soler", "parra", "esteban", "bravo", "gallardo", "rojas", "silva", "mendoza",
        "valdes", "acosta", "aguirre", "maldonado", "salazar", "paz", "rivera", "cardenas", "ponce", "quintero", "cordoba", "barrios",
        "villa", "mesa", "bermudez", "estrada", "robles", "bernal", "rey", "montes", "pineda", "figueroa", "zapata", "carvajal",
    ]

    /// "Jón Dagur Þorsteinsson" → "J. Þorsteinsson": first initial and the surname (with particles such as "van", "de", "El").
    static func eventName(_ full: String) -> String {
        let parts = full.split(separator: " ").map(String.init)
        guard parts.count > 1, let initial = parts.first?.first else { return full }
        let particles: Set<String> = ["van", "von", "de", "der", "den", "da", "di", "del", "della", "dos", "du", "el", "al", "le", "la", "ten", "ter", "bin", "ben", "mac", "mc"]
        var surname = [parts[parts.count - 1]]
        var i = parts.count - 2
        // Spanish and Latin American double surnames ("González López"): keep both when the word before the last is a common surname.
        let keepBoth = (UserDefaults.standard.object(forKey: "spanishSurnames") as? Bool) ?? true
        if keepBoth, i >= 1, spanishSurnames.contains(fold(parts[i])), spanishSurnames.contains(fold(parts[parts.count - 1])) {
            surname.insert(parts[i], at: 0)
            i -= 1
        }
        while i >= 1, particles.contains(parts[i].lowercased()) {
            surname.insert(parts[i], at: 0)
            i -= 1
        }
        return "\(initial). " + surname.joined(separator: " ")
    }

    private func row(_ e: J) -> some View {
        let isHome = e["team"]["id"].str == homeId
        let t = e["type"]["text"].str.lowercased()
        let who = e["participants"].array.map { p -> String in
            return Self.eventName(p["athlete"]["displayName"].str)
        }
        var icon = ""
        var what = e["type"]["text"].str
        if e["scoringPlay"].bool == true {
            icon = "⚽"
            what = t.contains("own") ? "Own goal" : t.contains("penalty") ? "Penalty" : (who.count > 1 ? "Assist: \(who[1])" : "Goal")
        } else if t.contains("yellow") {
            icon = "🟨"
        } else if t.contains("red") {
            icon = "🟥"
        } else if t.contains("substitution") {
            icon = "⇄"
            what = who.count > 1 ? "Off: \(who[1])" : "Substitution"
        }
        let content = VStack(alignment: isHome ? .trailing : .leading, spacing: 1) {
            HStack(spacing: 5) {
                Text(icon).font(.caption)
                Text(who.first ?? "").font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            Text(what).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        return HStack {
            Group { if isHome { content } else { Color.clear } }.frame(maxWidth: .infinity, alignment: .trailing)
            Text(e["clock"]["displayValue"].str).font(.footnote.weight(.bold)).foregroundStyle(Theme.secondary).frame(width: 44)
            Group { if !isHome { content } else { Color.clear } }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
    }
}

private struct LineupsCard: View {
    let league: League
    let summary: J
    let left: Side
    let right: Side
    let home: Side
    let away: Side

    var body: some View {
        let rosters = summary["rosters"].array
        let l = rosters.first { $0["team"]["id"].str == left.id }
        let r = rosters.first { $0["team"]["id"].str == right.id }
        let h = rosters.first { $0["team"]["id"].str == home.id }
        let a = rosters.first { $0["team"]["id"].str == away.id }
        let events = summary["keyEvents"].array
        if let h, let a, !h["roster"].array.isEmpty, !a["roster"].array.isEmpty {
            PitchView(
                league: league,
                home: (home, h["formation"].str, Formation.lines(roster: h["roster"].array, formation: h["formation"].str, events: events)),
                away: (away, a["formation"].str, Formation.lines(roster: a["roster"].array, formation: a["formation"].str, events: events))
            )
        }
        if l == nil || r == nil || (l?["roster"].array.isEmpty ?? true) {
            MessageCard(text: "Lineups are announced about an hour before kick-off.")
        }
        if let l, let r, !l["roster"].array.isEmpty, !r["roster"].array.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle("Lineups")
                HStack(alignment: .top, spacing: 14) {
                    column(l, left)
                    column(r, right)
                }
            }
            .card()
        }
    }

    private func column(_ r: J, _ s: Side) -> some View {
        let roster = r["roster"].array
        let starters = roster.filter { $0["starter"].bool == true }.sorted { ($0["formationPlace"].int ?? 0) < ($1["formationPlace"].int ?? 0) }
        let subs = roster.filter { $0["starter"].bool != true && $0["subbedIn"].bool == true }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                LogoView(url: s.logo, fallback: s.abbr, size: 18)
                Text(s.short).font(.subheadline.weight(.bold)).lineLimit(1)
            }
            Text(r["formation"].str).font(.caption).foregroundStyle(Theme.secondary).padding(.bottom, 6)
            ForEach(Array((starters + subs).enumerated()), id: \.offset) { _, p in
                let sub = p["starter"].bool != true
                NavigationLink(value: Route.player(leagueId: league.id, playerId: p["athlete"]["id"].str)) {
                HStack(spacing: 6) {
                    Text(p["jersey"].str).foregroundStyle(Theme.secondary).frame(width: 20, alignment: .trailing)
                    Text(p["athlete"]["displayName"].str + (p["subbedOut"].bool == true ? " ↓" : "") + (sub ? " ↑" : ""))
                        .lineLimit(1)
                        .foregroundStyle(sub ? Theme.secondary : .white)
                    Spacer(minLength: 2)
                    Text(p["position"]["abbreviation"].str).font(.caption2).foregroundStyle(Theme.secondary)
                }
                .font(.caption)
                .padding(.vertical, 5)
                .overlay(alignment: .top) { Divider().overlay(Theme.separator) }
                .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct GameInfoCard: View {
    let summary: J

    var body: some View {
        let gi = summary["gameInfo"]
        var rows: [(String, String)] = []
        if let v = gi["venue"]["fullName"].string {
            let city = gi["venue"]["address"]["city"].string.map { ", \($0)" } ?? ""
            rows.append(("Venue", v + city))
        }
        if let a = gi["attendance"].int, a > 0 { rows.append(("Attendance", a.formatted())) }
        let refs = gi["officials"].array.compactMap { $0["displayName"].string ?? $0["fullName"].string }
        if !refs.isEmpty { rows.append(("Officials", refs.prefix(3).joined(separator: ", "))) }
        return Group {
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    CardTitle("Game Info")
                    ForEach(rows, id: \.0) { row in
                        HStack(alignment: .top) {
                            Text(row.0).foregroundStyle(Theme.secondary)
                            Spacer()
                            Text(row.1).multilineTextAlignment(.trailing)
                        }
                        .font(.subheadline)
                        .padding(.vertical, 7)
                        .overlay(alignment: .top) { Divider().overlay(Theme.separator) }
                    }
                }
                .card()
            }
        }
    }
}


/// 3. Liga (OpenLigaDB): header and goals; the API has no lineups or statistics.
private struct OpenLigaGameDetail: View {
    let game: Game
    var embedded = false
    let dismiss: () -> Void

    var body: some View {
        let left = game.home, right = game.away
        VStack(spacing: 14) {
            GameHero(game: game, left: left, right: right, note: game.note, embedded: embedded, dismiss: dismiss)
            if let place = WeatherPlace.thirdLiga(home: left.name), showsWeather(game) {
                WeatherCard(place: place, start: game.date, live: game.state == .live, label: "at kick-off")
                    .padding(.horizontal, 16)
            }
            VStack(alignment: .leading, spacing: 0) {
                CardTitle("Goals")
                if game.scorers.isEmpty {
                    Text(game.state == .pre ? "Goals appear here once the match starts." : "No goals.")
                        .font(.subheadline).foregroundStyle(Theme.secondary).padding(.vertical, 6)
                }
                ForEach(Array(game.scorers.enumerated()), id: \.offset) { i, sc in
                    if i > 0 { Divider().overlay(Theme.separator) }
                    let home = sc.teamId == left.id
                    HStack {
                        Text(home ? sc.text : "").frame(maxWidth: .infinity, alignment: .trailing)
                        Image(systemName: "soccerball").font(.caption).foregroundStyle(Theme.secondary).frame(width: 28)
                        Text(home ? "" : sc.text).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.subheadline)
                    .padding(.vertical, 8)
                }
                Text("3. Liga data: OpenLigaDB").font(.caption2).foregroundStyle(Theme.tertiary).padding(.top, 6)
            }
            .card()
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 40)
    }
}
