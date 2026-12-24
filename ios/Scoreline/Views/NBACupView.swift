import SwiftUI

struct NBACupView: View {
    @State private var openGame: Game?
    @EnvironmentObject private var store: AppStore

    var body: some View {
        ScrollView {
            NBACupContent(openGame: $openGame).padding(16)
        }
        .background(PageBackground(color: "1d428a"))
        .navigationTitle("NBA Cup")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .sheet(item: $openGame) { g in
            NavigationStack {
                GameDetailView(game: g).navigationDestination(for: Route.self) { RouteView(route: $0) }
            }
            .presentationBackground { PageBackground(color: g.league.color) }
            .environment(\.pageColor, g.league.color)
            .environmentObject(store)
        }
    }
}

/// The Cup itself (header, Groups / Knockout, tables and games): the NBA page's third tab, and the old Cup screen.
struct NBACupContent: View {
    var refresh = 0
    @Binding var openGame: Game?
    @State private var tab = 0
    @EnvironmentObject private var store: AppStore
    private let year = ESPN.nbaCupYear()

    var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    NBACupLogo(height: 48)
                    Text("NBA Cup").font(.title.weight(.heavy))
                }
                .padding(.horizontal, 4)
                Picker("", selection: $tab) {
                    Text("Groups").tag(0)
                    Text("Knockout").tag(1)
                }
                .pickerStyle(.segmented)
                Loader(id: "nbacup-\(year)-\(refresh)",
                       poll: { (d: NBACupData) in
                           let games = d.groups.flatMap { $0.games } + d.knockout.flatMap { $0.games }
                           return games.compactMap { gamePoll($0.state, start: $0.date, live: 30) }.min()
                       },
                       load: { try await NBACup.load(year: year) }) { data in
                    if tab == 0 {
                        if data.groups.isEmpty { MessageCard(text: "Groups not available yet.") }
                        ForEach(data.groups) { g in
                            CupGroupTable(group: g, qualified: data.qualified, final: data.groupStageDone)
                            if !g.games.isEmpty {
                                GameList(games: g.games, openGame: $openGame, showDayHeaders: true)
                                    .padding(.horizontal, 14)
                                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                            }
                        }
                    } else {
                        if data.knockout.isEmpty {
                            MessageCard(text: "The matchups are set once the group stage is over. Quarterfinals are hosted by the higher seeds; the semifinals and the championship are played in Las Vegas.")
                        }
                        ForEach(["Quarterfinals", "Semifinals", "Championship"], id: \.self) { name in
                            let count = name == "Quarterfinals" ? 4 : name == "Semifinals" ? 2 : 1
                            SectionHeader(title: name)
                            if let round = data.knockout.first(where: { $0.round == name }) {
                                GameList(games: round.games, openGame: $openGame, showDayHeaders: true)
                                    .padding(.horizontal, 14)
                                    .padding(.bottom, 6)
                                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                            } else {
                                VStack(spacing: 0) {
                                    ForEach(0..<count, id: \.self) { i in
                                        if i > 0 { Divider().overlay(Theme.separator) }
                                        HStack {
                                            Text("TBD").frame(maxWidth: .infinity)
                                            Text("vs").font(.caption).foregroundStyle(Theme.tertiary)
                                            Text("TBD").frame(maxWidth: .infinity)
                                        }
                                        .font(.headline)
                                        .foregroundStyle(Theme.secondary)
                                        .padding(.vertical, 16)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                            }
                        }
                    }
                }
            }
    }
}

private struct CupGroupTable: View {
    let group: NBACupGroup
    let qualified: Set<String>
    var final = false
    @EnvironmentObject private var store: AppStore

    private let cols: [(String, String, CGFloat)] = [("wins", "W", 26), ("losses", "L", 26), ("pointsFor", "PF", 40),
                                                     ("pointsAgainst", "PA", 40), ("differential", "PD", 40)]

    /// Nothing until every group game is played; then a = group winner, w = wild card, e = eliminated.
    private func zoneFor(index i: Int, id: String) -> Zone? {
        guard final else { return nil }
        if !qualified.contains(id) { return Self.eliminated }
        return i == 0 ? Self.winner : Self.wildCard
    }

    private static let winner = Zone(label: "a", color: Color(hex: "30d158"))
    private static let wildCard = Zone(label: "w", color: Color(hex: "64d2ff"))
    private static let eliminated = Zone(label: "e", color: Color(hex: "ff453a"))

    var body: some View {
        let favs = store.favoriteTeamIds("nba")
        VStack(alignment: .leading, spacing: 0) {
            Text(group.name).font(.headline).padding(.bottom, 10)
            HStack(spacing: 4) {
                Text("#").frame(width: 24, alignment: .leading)
                Text("Team").frame(maxWidth: .infinity, alignment: .leading)
                ForEach(cols, id: \.0) { Text($0.1).frame(width: $0.2, alignment: .trailing) }
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Theme.secondary)
            .padding(.bottom, 6)
            ForEach(Array(group.rows.enumerated()), id: \.element.id) { i, r in
                let zone: Zone? = zoneFor(index: i, id: r.id)
                if i > 0 { Divider().overlay(Theme.separator) }
                NavigationLink(value: Route.team(leagueId: "nba", teamId: r.id)) {
                    HStack(spacing: 4) {
                        HStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 1.5).fill(zone?.color ?? .clear).frame(width: 3, height: 18)
                            Text("\(i + 1)").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondary)
                        }
                        .frame(width: 24, alignment: .leading)
                        HStack(spacing: 6) {
                            LogoView(url: r.logo, fallback: r.abbr, size: 20)
                            Text(r.abbr).font(.system(size: 14, weight: .semibold))
                            if let zone { Text(zone.label).font(.system(size: 11, weight: .bold)).foregroundStyle(zone.color) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(cols, id: \.0) { c in
                            Text(r.stats[c.0] ?? "–").frame(width: c.2, alignment: .trailing)
                                .fontWeight(c.0 == "wins" ? .heavy : .regular)
                        }
                    }
                    .font(.subheadline)
                    .monospacedDigit()
                    .padding(.vertical, 8)
                    .background(favs.contains(r.id) ? Color.yellow.opacity(0.10) : .clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    let on = favs.contains(r.id)
                    Button {
                        store.toggle(Favorite(leagueId: "nba", entityId: r.id, name: r.name, abbr: r.abbr, logo: r.logo))
                    } label: {
                        Label(on ? "Remove from My Teams" : "Add to My Teams", systemImage: on ? "star.slash" : "star")
                    }
                }
            }
            if final {
                HStack(spacing: 12) {
                    key(Self.winner, "Group winner")
                    key(Self.wildCard, "Wild card")
                    key(Self.eliminated, "Eliminated")
                }
                .font(.caption2)
                .padding(.top, 8)
            }
        }
        .card()
    }

    private func key(_ zone: Zone, _ text: String) -> some View {
        HStack(spacing: 4) {
            Text(zone.label).fontWeight(.bold).foregroundStyle(zone.color)
            Text(text).foregroundStyle(Theme.secondary)
        }
    }
}

/// The NBA Cup wordmark is wide and partly dark navy: show it full width on a light badge.
struct NBACupLogo: View {
    var height: CGFloat = 34
    var body: some View {
        CachedImage(url: LogoAssets.nbaCup) { phase in
            if case .success(let img) = phase {
                img.resizable().scaledToFit()
            } else {
                Text("NBA Cup").font(.caption.weight(.heavy)).foregroundStyle(.black)
            }
        }
        .frame(width: height * 2.35, height: height)
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
