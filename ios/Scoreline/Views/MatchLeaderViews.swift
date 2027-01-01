import SwiftUI
import UIKit

/// BBL game leaders (points, rebounds, assists) from the box score; before tip-off,
/// each team's season leaders from the BBL statistics page.
struct BBLLeadersCard: View {
    let detail: BBL.GameDetail
    let left: Side
    let right: Side

    private struct Leader { let id: String; let name: String; let position: String; let photo: URL?; let value: String }
    private static let cats: [(label: String, index: Int)] = [("Points", 1), ("Rebounds", 5), ("Assists", 6)]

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
            let league = detail.game.league
            Loader(id: "season-leaders-\(league.id)-\(left.id)-\(right.id)",
                   load: { () async throws -> [[TeamLeaders.Leader]] in
                       async let a = TeamLeaders.load(league, teamId: left.id, teamName: left.name)
                       async let b = TeamLeaders.load(league, teamId: right.id, teamName: right.name)
                       return await [a, b]
                   }) { sides in
                card(title: "Season Leaders", rows: Self.cats.map { c in
                    (c.label + " per game", seasonLeader(sides.first ?? [], c.label), seasonLeader(sides.last ?? [], c.label))
                })
            }
        }
    }

    private func seasonLeader(_ list: [TeamLeaders.Leader], _ category: String) -> Leader? {
        list.first { $0.category == category }.map {
            Leader(id: $0.playerId, name: $0.name, position: $0.position ?? "", photo: $0.headshot, value: $0.value)
        }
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
            NavigationLink(value: Route.player(leagueId: detail.game.leagueId, playerId: l.id)) {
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

struct GameLeadersCard: View {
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
struct MLBSummaryCards: View {
    let league: League
    let game: Game
    let comp: J

    var body: some View {
        Loader(id: "mlb-extra-\(game.id)-\(game.state.rawValue)", load: { () async throws -> J in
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

// MARK: - Rugby
