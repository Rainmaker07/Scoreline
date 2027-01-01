import SwiftUI
import UIKit

struct RugbyEventsCard: View {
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

struct RugbyLineupsCard: View {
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
                    Text("REPLACEMENTS").font(.scaled(size: 9, weight: .bold)).foregroundStyle(Theme.secondary).padding(.top, 8)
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

struct TimelineCard: View {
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

    private func row(_ e: J) -> some View {
        let isHome = e["team"]["id"].str == homeId
        let t = e["type"]["text"].str.lowercased()
        let who = e["participants"].array.map { p -> String in
            return PlayerNames.eventName(p["athlete"]["displayName"].str)
        }
        var icon = ""
        var what = e["type"]["text"].str
        if e["scoringPlay"].bool == true {
            icon = "⚽"
            what = t.contains("own") ? "Own goal" : t.contains("penalty") ? "Penalty" : (who.count > 1 ? "Assist: \(who[1])" : "Goal")
        } else if t.contains("yellow") {
            icon = "🟨"
        } else if t.contains("card") && t.contains("red") {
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

struct LineupsCard: View {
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

struct GameInfoCard: View {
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
struct OpenLigaGameDetail: View {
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
