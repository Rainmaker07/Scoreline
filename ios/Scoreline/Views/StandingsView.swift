import SwiftUI

// MARK: - Columns

private struct Col {
    let key: String
    let label: String
    var strong = false
    var width: CGFloat = 30
}

private func columns(_ league: League) -> [Col] {
    switch league.family {
    case .rugby:
        // Draws are rare in rugby: they live in the expanded row so club names fit.
        return [Col(key: "gamesPlayed", label: "P", width: 20), Col(key: "gamesWon", label: "W", width: 20),
                Col(key: "gamesLost", label: "L", width: 20),
                Col(key: "pointsDifference", label: "PD", width: 34), Col(key: "bonusPoints", label: "BP", width: 24),
                Col(key: "points", label: "Pts", strong: true, width: 28)]
    case .soccer:
        return [Col(key: "gamesPlayed", label: "P", width: 22), Col(key: "wins", label: "W", width: 22),
                Col(key: "ties", label: "D", width: 22), Col(key: "losses", label: "L", width: 22),
                Col(key: "pointDifferential", label: "GD", width: 32), Col(key: "points", label: "Pts", strong: true, width: 30)]
    case .baseball:
        return [Col(key: "wins", label: "W", width: 28), Col(key: "losses", label: "L", width: 28),
                Col(key: "winPercent", label: "PCT", strong: true, width: 40), Col(key: "gamesBehind", label: "GB", width: 32),
                Col(key: "Last Ten Games", label: "L10", width: 34), Col(key: "streak", label: "STRK", width: 36)]
    default:
        if league.id == "bcl" {
            // Wikipedia's tables have no streak, and the club names are long.
            return [Col(key: "wins", label: "W", width: 24), Col(key: "losses", label: "L", width: 24),
                    Col(key: "winPercent", label: "PCT", strong: true, width: 40), Col(key: "differential", label: "+/-", width: 40)]
        }
        if league.source.wholeSchedule {
            // Five columns so names like "Braunschweig" fit; L10 is in the expanded row.
            return [Col(key: "wins", label: "W", width: 24), Col(key: "losses", label: "L", width: 24),
                    Col(key: "winPercent", label: "PCT", strong: true, width: 40), Col(key: "differential", label: "+/-", width: 40),
                    Col(key: "streak", label: "STRK", width: 34)]
        }
        return [Col(key: "wins", label: "W", width: 26), Col(key: "losses", label: "L", width: 26),
                Col(key: "winPercent", label: "PCT", strong: true, width: 40), Col(key: "gamesBehind", label: "GB", width: 32),
                Col(key: "Last Ten Games", label: "L10", width: 32), Col(key: "streak", label: "STRK", width: 36)]
    }
}

/// Extra stats shown when a row is tapped.
private func details(_ league: League) -> [Col] {
    switch league.family {
    case .rugby:
        return [Col(key: "gamesDrawn", label: "Drawn"), Col(key: "pointsFor", label: "Points for"), Col(key: "pointsAgainst", label: "Points against"),
                Col(key: "triesFor", label: "Tries for"), Col(key: "triesAgainst", label: "Tries against"),
                Col(key: "bonusPointsTry", label: "Try bonus points"), Col(key: "bonusPointsLosing", label: "Losing bonus points")]
    case .soccer:
        return [Col(key: "pointsFor", label: "Goals for"), Col(key: "pointsAgainst", label: "Goals against")]
    case .baseball:
        return [Col(key: "Home", label: "Home"), Col(key: "Road", label: "Away"), Col(key: "pointsFor", label: "Runs scored"),
                Col(key: "pointsAgainst", label: "Runs allowed"), Col(key: "pointDifferential", label: "Run differential"),
                Col(key: "vs. Div.", label: "vs. Division")]
    default:
        if league.source.wholeSchedule {
            return [Col(key: "Last Ten Games", label: "Last 10"), Col(key: "Home", label: "Home"), Col(key: "Road", label: "Away"),
                    Col(key: "pointsFor", label: "Points scored"), Col(key: "pointsAgainst", label: "Points allowed"),
                    Col(key: "gamesPlayed", label: "Games")]
        }
        return [Col(key: "Home", label: "Home"), Col(key: "Road", label: "Away"), Col(key: "avgPointsFor", label: "Points per game"),
                Col(key: "avgPointsAgainst", label: "Opp. points per game"), Col(key: "differential", label: "Point differential"),
                Col(key: "vs. Conf.", label: "vs. Conference")]
    }
}

/// Shorter forms for names that don't fit the table on a 390-pt-wide phone.
/// Short form for names that don't fit: the first word as an initial ("D. Zagreb").
func shortForm(_ name: String) -> String {
    // Club short forms people actually use, before the initial rule.
    let known = ["Bayern München": "Bayern", "Mönchengladbach": "M'gladbach", "Borussia Mönchengladbach": "M'gladbach",
                 "Hapoel Be'er Sheva": "Hapoel B. Sheva", "Slovan Bratislava": "Slovan", "Dynamo Dresden": "Dynamo Dresden",
                 "Inter D'Escaldes": "Inter Escaldes", "Hamburger SV": "HSV"]
    if let k = known[name] { return k }
    let words = name.split(separator: " ").map(String.init)
    guard words.count > 1, let first = words.first?.first else { return name }
    // Never turn "Hamburger SV" / "Hannover 96" into "H. SV" / "H. 96": a trailing acronym or number stays with the full name.
    let rest = words.dropFirst()
    if rest.allSatisfy({ $0.count <= 3 && $0.allSatisfy { $0.isUppercase || $0.isNumber } }) { return name }
    return "\(first). " + words.dropFirst().joined(separator: " ")
}

func tableName(_ name: String) -> String {
    let map: [String: String] = [
        "Wolverhampton": "Wolves", "Wolverhampton Wanderers": "Wolves", "Nottingham Forest": "Forest", "Nott'm Forest": "Forest",
        "Kaiserslautern": "Kaiserslautern", "Mönchengladbach": "Mönchengladbach", "Bor. Mönchengladbach": "Mönchengladbach",
        "Gladbach": "Mönchengladbach", "Greuther Furth": "Greuther Fürth",
        "E Braunschweig": "Braunschweig", "Eintracht Braunschweig": "Braunschweig", "TSV Eintracht Braunschweig": "Braunschweig",
        "Leicester Tigers": "Leicester", "Gloucester Rugby": "Gloucester", "Harlequins": "Quins", "Northampton Saints": "Northampton",
        "Sale Sharks": "Sale", "Exeter Chiefs": "Exeter", "Newcastle Red Bulls": "Newcastle", "Newcastle Falcons": "Newcastle",
        "Bristol Bears": "Bristol", "Bath Rugby": "Bath", "Bristol Rugby": "Bristol", "Saracens": "Saracens",
    ]
    if let m = map[name] { return m }
    return name.replacingOccurrences(of: " Rugby", with: "")
}

// MARK: - Zones

struct Zone: Equatable {
    let label: String
    let color: Color
}

private func soccerZone(_ text: String?) -> Zone? {
    guard let text, !text.isEmpty else { return nil }
    let t = text.lowercased()
    let color: Color
    if t.contains("relegation playoff") || t.contains("relegation play-off") { color = Color(hex: "ff9f0a") }
    else if t.contains("relegation") || t.contains("eliminated") { color = Color(hex: "ff453a") }
    else if t.contains("promotion playoff") || t.contains("promotion play-off") { color = Color(hex: "64d2ff") }
    else if t.contains("promotion") || t.contains("round of 16") { color = Color(hex: "30d158") }
    else if t.contains("champions league") { color = Color(hex: "0a84ff") }
    else if t.contains("europa") { color = Color(hex: "ff9f0a") }
    else if t.contains("conference") { color = Color(hex: "30d158") }
    else if t.contains("unseeded") { color = Color(hex: "5e5ce6") }
    else if t.contains("playoff") { color = Color(hex: "64d2ff") }
    else { color = Color(white: 0.6) }
    var label = text
    label = label.replacingOccurrences(of: "Qualifies for round of 16", with: "Round of 16")
    label = label.replacingOccurrences(of: "Knockout phase playoffs", with: "Knockout play-offs")
    return Zone(label: label, color: color)
}

private func zones(_ league: League, group: StandingGroup, rows: [StandingRow], divisions: Bool) -> [Zone?] {
    let n = rows.count
    func byIndex(_ f: (Int) -> Zone?) -> [Zone?] { (0..<n).map(f) }
    let playoffs = Zone(label: "Playoffs", color: Color(hex: "30d158"))
    let playIn = Zone(label: "Play-In", color: Color(hex: "ff9f0a"))
    switch league.family {
    case .rugby:
        return byIndex { i in i < 4 ? Zone(label: "Play-offs", color: Color(hex: "30d158")) : nil }
    case .soccer:
        return rows.map { soccerZone($0.noteText) }
    case .baseball:
        if divisions { return byIndex { i in i == 0 ? Zone(label: "Division Leader", color: Color(hex: "30d158")) : nil } }
        return byIndex { i in
            i < 3 ? Zone(label: "Division Leaders", color: Color(hex: "30d158"))
                : i < 6 ? Zone(label: "Wild Card", color: Color(hex: "64d2ff")) : nil
        }
    default:
        if league.source.wholeSchedule {
            if league.id == "eurocup" || league.id == "bcl" { return Array(repeating: nil, count: n) }
            let relegation = league.id == "bbl"
            return byIndex { i in
                i < 6 ? playoffs : i < 10 ? playIn : relegation && i >= n - 2 ? Zone(label: "Relegation", color: Color(hex: "ff453a")) : nil
            }
        }
        if divisions { return Array(repeating: nil, count: n) }
        return byIndex { i in i < 6 ? playoffs : i < 10 ? playIn : nil }
    }
}

// MARK: - Live football table

struct LiveInfo: Hashable {
    let text: String
    let movement: Int
    /// Goals for minus against in the live match (colours the score line).
    var margin: Int = 0
}

/// Adds finished matches that ESPN's table has not counted yet (points 3/1/0, goals).
/// `headToHead`: leagues where level teams aren't split by goal difference (La Liga, Serie A):
/// they then keep the order ESPN gave them.
/// The football order: points, goal difference, goals; with `headToHead` level teams keep their old order.
private func tableOrder(_ x: StandingRow, _ y: StandingRow, before: [String: Int], headToHead: Bool) -> Bool {
    func n(_ r: StandingRow, _ k: String) -> Int { Int((r.stats[k] ?? "").replacingOccurrences(of: "+", with: "")) ?? 0 }
    if headToHead {
        let a = n(x, "points"), b = n(y, "points")
        return a != b ? a > b : (before[x.id] ?? 0) < (before[y.id] ?? 0)
    }
    return (n(x, "points"), n(x, "pointDifferential"), n(x, "pointsFor")) > (n(y, "points"), n(y, "pointDifferential"), n(y, "pointsFor"))
}

func applyFinished(_ rows: [StandingRow], pending: [String: [Game]], headToHead: Bool = false) -> [StandingRow] {
    guard !pending.isEmpty else { return rows }
    var updated = rows.map { row -> StandingRow in
        guard let games = pending[row.id] else { return row }
        var s = row.stats
        func bump(_ k: String, _ by: Int) { s[k] = String((Int(s[k] ?? "") ?? 0) + by) }
        for g in games {
            let me = g.home.id == row.id ? g.home : g.away
            let other = g.home.id == row.id ? g.away : g.home
            let gf = Int(me.score ?? "") ?? 0, ga = Int(other.score ?? "") ?? 0
            bump("gamesPlayed", 1); bump("pointsFor", gf); bump("pointsAgainst", ga)
            if gf > ga { bump("wins", 1); bump("points", 3) } else if gf == ga { bump("ties", 1); bump("points", 1) } else { bump("losses", 1) }
        }
        let gd = (Int(s["pointsFor"] ?? "") ?? 0) - (Int(s["pointsAgainst"] ?? "") ?? 0)
        s["pointDifferential"] = gd > 0 ? "+\(gd)" : "\(gd)"
        return StandingRow(id: row.id, name: row.name, short: row.short, abbr: row.abbr, logo: row.logo,
                           stats: s, noteColor: row.noteColor, noteText: row.noteText)
    }
    let before = Dictionary(rows.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    updated.sort { tableOrder($0, $1, before: before, headToHead: headToHead) }
    let zones = rows.map { ($0.noteText, $0.noteColor) }
    return updated.enumerated().map { i, r in
        var s = r.stats
        s["rank"] = String(i + 1)
        let z = i < zones.count ? zones[i] : (nil, nil)
        return StandingRow(id: r.id, name: r.name, short: r.short, abbr: r.abbr, logo: r.logo,
                           stats: s, noteColor: z.1, noteText: z.0)
    }
}

/// Adds in-progress matches to the standings as if they ended at the current score.
/// `headToHead`: level teams keep ESPN's order instead of being split by goal difference.
func applyLive(_ rows: [StandingRow], games: [Game], headToHead: Bool = false) -> (rows: [StandingRow], live: [String: LiveInfo]) {
    let live = games.filter { $0.state == .live }
    guard !live.isEmpty else { return (rows, [:]) }
    let before = Dictionary(rows.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    var info: [String: (String, Int)] = [:]
    var updated = rows.map { row -> StandingRow in
        guard let g = live.first(where: { $0.home.id == row.id || $0.away.id == row.id }) else { return row }
        let me = g.home.id == row.id ? g.home : g.away
        let other = g.home.id == row.id ? g.away : g.home
        let gf = Int(me.score ?? "") ?? 0, ga = Int(other.score ?? "") ?? 0
        var s = row.stats
        func bump(_ k: String, _ by: Int) { s[k] = String((Int(s[k] ?? "") ?? 0) + by) }
        bump("gamesPlayed", 1)
        bump("pointsFor", gf)
        bump("pointsAgainst", ga)
        if gf > ga { bump("wins", 1); bump("points", 3) } else if gf == ga { bump("ties", 1); bump("points", 1) } else { bump("losses", 1) }
        let gd = (Int(s["pointsFor"] ?? "") ?? 0) - (Int(s["pointsAgainst"] ?? "") ?? 0)
        s["pointDifferential"] = gd > 0 ? "+\(gd)" : "\(gd)"
        // "0–0 @ GAL · 34'": opponent as a 3-letter code so the team's own name fits.
        let code = other.abbr.isEmpty ? other.short : other.abbr
        // Short status: "HT", "67'", "90'+3'" (no long words).
        let status = g.statusText.lowercased().contains("half") ? "HT" : g.statusText.replacingOccurrences(of: " ", with: "")
        info[row.id] = ("\(gf)–\(ga) \(g.home.id == row.id ? "vs" : "@") \(String(code.prefix(3))) · \(status)", gf - ga)
        return StandingRow(id: row.id, name: row.name, short: row.short, abbr: row.abbr, logo: row.logo,
                           stats: s, noteColor: row.noteColor, noteText: row.noteText)
    }
    updated.sort { tableOrder($0, $1, before: before, headToHead: headToHead) }
    // Zones belong to positions, not teams: keep each position's original zone.
    let zonesByPosition = rows.map { ($0.noteText, $0.noteColor) }
    var result: [StandingRow] = []
    var liveInfo: [String: LiveInfo] = [:]
    for (i, r) in updated.enumerated() {
        var s = r.stats
        s["rank"] = String(i + 1)
        let z = i < zonesByPosition.count ? zonesByPosition[i] : (nil, nil)
        result.append(StandingRow(id: r.id, name: r.name, short: r.short, abbr: r.abbr, logo: r.logo,
                                  stats: s, noteColor: z.1, noteText: z.0))
        let move = (before[r.id] ?? i) - i
        if let t = info[r.id] { liveInfo[r.id] = LiveInfo(text: t.0, movement: move, margin: t.1) }
        else if move != 0 { liveInfo[r.id] = LiveInfo(text: "", movement: move) }
    }
    return (result, liveInfo)
}

// MARK: - View

struct StandingsData {
    let groups: [StandingGroup]
    let liveGames: [Game]
    var includesResults = false
}

struct StandingsSection: View {
    let league: League
    var refresh = 0
    @State private var divisions = false

    /// The table shown in the "What if" calculator.
    @State private var whatIf: WhatIfTable?
    @AppStorage("whatIfEnabled") private var whatIfEnabled = false

    private struct WhatIfTable: Identifiable {
        let id = UUID()
        let groups: [StandingGroup]
    }

    var body: some View {
        VStack(spacing: 12) {
            if (league.id == "nba" || league.id == "mlb") {
                TextTabs(items: [false, true], selection: $divisions) {
                    $0 ? "Division" : (league.family == .baseball ? "League" : "Conference")
                }
            }
            Loader(id: "\(league.id)-standings-\(divisions)",
                   poll: { (d: StandingsData) in d.liveGames.isEmpty ? 180 : 30 },
                   savedFirst: true,
                   showsAge: true,
                   load: { () async throws -> StandingsData in
                       if league.source.wholeSchedule { return StandingsData(groups: try await league.source.standings(league, divisions: false), liveGames: []) }
                       async let running = liveForTable()
                       let groups = try await league.source.standings(league, divisions: divisions)
                       let live = await running
                       var fixed = groups
                       var extra = false
                       if league.family == .soccer && league.provider == .espn {
                           let pending = await ESPN.uncountedResults(league, rows: groups.flatMap(\.rows))
                           if !pending.isEmpty {
                               extra = true
                               fixed = groups.map { g in
                                   guard g.rows.contains(where: { pending[$0.id] != nil }) else { return g }
                                   return StandingGroup(name: g.name, rows: applyFinished(g.rows, pending: pending, headToHead: league.headToHead))
                               }
                           }
                       }
                       return StandingsData(groups: fixed, liveGames: live, includesResults: extra)
                   }) { data in
                if data.groups.isEmpty {
                    MessageCard(text: "No standings available.")
                } else {
                    let calculator = league.family == .soccer && !league.isCup && !league.isNationalTeams
                    VStack(spacing: 14) {
                        if data.includesResults {
                            Text("Includes results ESPN hasn't counted yet")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        ForEach(data.groups) { g in
                            StandingsTable(league: league, group: g, divisions: divisions, liveGames: data.liveGames,
                                           onWhatIf: calculator && whatIfEnabled && g.id == data.groups.first?.id
                                               ? { whatIf = WhatIfTable(groups: data.groups) } : nil)
                        }
                    }
                    .onAppear { if calculator && UserDefaults.standard.string(forKey: "shotWhatIf") != nil { whatIf = WhatIfTable(groups: data.groups) } }
                }
            }
        }
        .sheet(item: $whatIf) { WhatIfView(league: league, groups: $0.groups) }
    }
}

extension StandingsSection {
    /// Matches in progress that count for the table (knockout matches don't).
    private func liveForTable() async -> [Game] {
        guard league.family == .soccer else { return [] }
        let today = (try? await GameFeed.load(league, tab: .today)) ?? []
        return today.filter { $0.state == .live && !$0.isKnockout }
    }
}

struct StandingsTable: View {
    let league: League
    let group: StandingGroup
    var divisions = false
    var liveGames: [Game] = []
    var compact = false
    /// Shows the "What if" wand beside the title.
    var onWhatIf: (() -> Void)? = nil
    @State private var expanded: String?
    @EnvironmentObject private var store: AppStore

    var body: some View {
        let sorted = sortRows(league, group.rows, divisions: divisions)
        let applied: (rows: [StandingRow], live: [String: LiveInfo]) =
            league.family == .soccer ? applyLive(sorted, games: liveGames, headToHead: league.headToHead) : (rows: sorted, live: [:])
        let rows = applied.rows
        let live = applied.live
        let zs = zones(league, group: group, rows: rows, divisions: divisions)
        let cols = columns(league)
        let favs = store.favoriteTeamIds(league.id)

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                // Division view: "AL East" instead of "American League East".
                Text(divisions ? group.name.replacingOccurrences(of: "American League", with: "AL")
                                    .replacingOccurrences(of: "National League", with: "NL") : group.name)
                    .font(.headline)
                Spacer()
                if !live.filter({ !$0.value.text.isEmpty }).isEmpty {
                    HStack(spacing: 5) { LivePulse(); Text("LIVE") }
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(Theme.live)
                }
                if let onWhatIf {
                    Button(action: onWhatIf) {
                        Image(systemName: "wand.and.stars")
                            .font(.footnote.weight(.semibold))
                            .frame(width: 30, height: 30)
                            .background(Color.white.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("What if")
                }
            }
            .padding(.bottom, 10)

            header(cols)
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                let zone = zs[i]
                let prev = i > 0 ? zs[i - 1] : nil
                if i > 0 && zone != prev {
                    zoneSeparator(zone)
                } else if i == 0, let zone {
                    zoneLabel(zone).padding(.bottom, 2)
                } else if i > 0 {
                    Divider().overlay(Theme.separator)
                }
                row(r, index: i, zone: zone, cols: cols, live: live[r.id], favorite: favs.contains(r.id))
            }
        }
        .card()
    }

    private func header(_ cols: [Col]) -> some View {
        HStack(spacing: 4) {
            Text("#").frame(width: 24, alignment: .leading)
            Text("Team").frame(maxWidth: .infinity, alignment: .leading)
            ForEach(cols, id: \.key) { Text($0.label).frame(width: $0.width, alignment: .trailing) }
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(Theme.secondary)
        .padding(.bottom, 6)
    }

    private func zoneLabel(_ z: Zone) -> some View {
        HStack(spacing: 6) {
            Circle().fill(z.color).frame(width: 7, height: 7)
            Text(z.label.uppercased()).font(.scaled(size: 10, weight: .bold)).foregroundStyle(z.color)
        }
        .padding(.top, 4)
    }

    @ViewBuilder private func zoneSeparator(_ z: Zone?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Rectangle().fill(Color.white.opacity(0.55)).frame(height: 1.5)
            if let z { zoneLabel(z) }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private func movement(_ m: Int?) -> some View {
        if let m, m != 0 {
            Text(m > 0 ? "▲\(m)" : "▼\(-m)")
                .font(.scaled(size: 9, weight: .bold))
                .foregroundStyle(m > 0 ? Theme.win : Theme.live)
        }
    }

    private func row(_ r: StandingRow, index: Int, zone: Zone?, cols: [Col], live: LiveInfo?, favorite: Bool) -> some View {
        let isOpen = expanded == r.id
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy) { expanded = isOpen ? nil : r.id }
            } label: {
                HStack(spacing: 4) {
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 1.5).fill(zone?.color ?? .clear).frame(width: 3, height: 18)
                        Text(r.stats["rank"].flatMap { league.family == .soccer || league.family == .rugby || league.source.wholeSchedule ? $0 : nil } ?? "\(index + 1)")
                            .foregroundStyle(Theme.secondary)
                            .font(.footnote.weight(.semibold))
                    }
                    .frame(width: 24, alignment: .leading)
                    HStack(spacing: 6) {
                        LogoView(url: r.logo, fallback: r.abbr, size: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            let hasLine = !(live?.text ?? "").isEmpty
                            HStack(spacing: 4) {
                                // One line, never cut: the full name if it fits, else slightly smaller,
                                // else a short form ("Dinamo Zagreb" -> "D. Zagreb").
                                let name = league.family == .soccer || league.family == .rugby || league.source.wholeSchedule ? tableName(r.short) : r.abbr
                                ViewThatFits(in: .horizontal) {
                                    Text(name).lineLimit(1)
                                    Text(name).lineLimit(1).font(.scaled(size: 12.5, weight: .semibold))
                                    if league.id == "bcl" {
                                        // In full, on two lines.
                                        Text(name).lineLimit(2).font(.scaled(size: 12.5, weight: .semibold))
                                            .fixedSize(horizontal: false, vertical: true)
                                    } else {
                                        Text(shortForm(name)).lineLimit(1).minimumScaleFactor(0.8)
                                    }
                                }
                                .font(.scaled(size: 14, weight: .semibold))
                                if !hasLine { movement(live?.movement) }
                            }
                            if let t = live?.text, !t.isEmpty {
                                // The rank change moves to the score line, leaving room for the name.
                                HStack(spacing: 4) {
                                    Text(t).font(.scaled(size: 10, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .foregroundStyle((live?.margin ?? 0) > 0 ? Theme.win : (live?.margin ?? 0) < 0 ? Theme.live : Theme.secondary)
                                    movement(live?.movement)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(cols, id: \.key) { c in
                        Text(r.stats[c.key] ?? "–")
                            .fontWeight(c.strong ? .heavy : .regular)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(width: c.width, alignment: .trailing)
                    }
                }
                .font(.subheadline)
                .monospacedDigit()
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOpen {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(details(league), id: \.key) { c in
                        if let v = r.stats[c.key], !v.isEmpty {
                            HStack {
                                Text(c.label).foregroundStyle(Theme.secondary)
                                Spacer()
                                Text(v).monospacedDigit()
                            }
                            .font(.footnote)
                        }
                    }
                    if let z = zone {
                        HStack {
                            Text("Zone").foregroundStyle(Theme.secondary)
                            Spacer()
                            Text(z.label).foregroundStyle(z.color)
                        }
                        .font(.footnote)
                    }
                    if league.hasTeamPages { NavigationLink(value: Route.team(leagueId: league.id, teamId: r.id)) {
                        HStack {
                            Text("Team page").font(.footnote.weight(.semibold))
                            Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                    }
                }
                .padding(.leading, 28)
                .padding(.bottom, 10)
                .transition(.opacity)
            }
        }
        .background(favorite ? Color.yellow.opacity(0.10) : .clear)
        .contextMenu {
            let fav = Favorite(leagueId: league.id, entityId: r.id, name: r.name, abbr: r.abbr, logo: r.logo)
            if league.hasTeamPages { Button {
                store.toggle(fav)
            } label: {
                Label(favorite ? "Remove from My Teams" : "Add to My Teams", systemImage: favorite ? "star.slash" : "star")
            } }
        }
    }
}
