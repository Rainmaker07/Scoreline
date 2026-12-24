import SwiftUI

struct RiderList: View {
    let riders: [RiderResult]
    var teams = false
    @EnvironmentObject private var store: AppStore
    var body: some View {
        let starred = store.favoriteNames(kind: .rider)
        ForEach(Array(riders.enumerated()), id: \.offset) { i, r in
            if i > 0 { Divider().overlay(Theme.separator) }
            row(r, starred: !teams && starred.contains(r.name.lowercased()))
        }
    }

    /// Rider name and team are separate links (a link inside a link doesn't receive taps).
    private func row(_ r: RiderResult, starred: Bool) -> some View {
        HStack(spacing: 10) {
            Text("\(r.rank)").font(.footnote.weight(.bold)).foregroundStyle(Theme.secondary).frame(width: 22, alignment: .leading)
            if teams { TeamLogoBadge(name: r.name, logo: nil) } else { RiderAvatar(name: r.name, team: r.team, size: 34) }
            VStack(alignment: .leading, spacing: 1) {
                NavigationLink(value: teams ? Route.cyclingTeam(r.name) : Route.rider(name: r.name)) {
                    HStack(spacing: 5) {
                        Text(r.name).font(.subheadline.weight(.bold)).lineLimit(2).multilineTextAlignment(.leading)
                        if let c = r.country { Text(c).font(.caption2.weight(.semibold)).foregroundStyle(Theme.secondary) }
                    }
                }
                .buttonStyle(.plain)
                if !r.team.isEmpty {
                    NavigationLink(value: Route.cyclingTeam(r.team)) {
                        Text(r.team).font(.caption).foregroundStyle(Theme.secondary).lineLimit(2).multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer()
            Text(r.value).font(.footnote.weight(.semibold)).monospacedDigit().lineLimit(1).fixedSize()
        }
        .padding(.vertical, 8)
        .background(starred ? Color.yellow.opacity(0.10) : .clear)
    }
}

struct KindBadge: View {
    let kind: StageKind
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: kind.symbol)
            Text(kind.label.uppercased())
        }
        .lineLimit(1)
        .fixedSize()
        .font(.system(size: 10, weight: .bold))
        .foregroundStyle(colors.fg)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(colors.bg, in: RoundedRectangle(cornerRadius: 6))
    }

    private var colors: (fg: Color, bg: Color) {
        switch kind {
        case .flat: return (Color(hex: "4ade80"), Color(hex: "1f3b2a"))
        case .hilly: return (Color(hex: "facc15"), Color(hex: "3b331f"))
        case .mountain: return (Color(hex: "f87171"), Color(hex: "3b1f1f"))
        case .itt, .ttt: return (Color(hex: "60a5fa"), Color(hex: "1f2b3b"))
        }
    }
}


/// All WorldTeams (sorted by season wins) and ProTeams; each opens the team page.
struct CyclingTeamsView: View {
    var refresh = 0

    private struct Row: Identifiable {
        var id: String { team.name }
        let team: CyclingTeams.Team
        let logo: URL?
        let wins: Int?
        let winsYear: Int?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Loader(id: "wt-teams-\(refresh)", load: { () async throws -> [Row] in
                let teams = try await CyclingTeams.worldTeams()
                // Logo and season wins from each team page (six at a time).
                let rows: [Row] = await withTaskGroup(of: Row.self) { group in
                    var out: [Row] = []
                    var next = 0
                    while next < min(6, teams.count) {
                        let t = teams[next]
                        group.addTask {
                            let p = try? await CyclingPeople.team(t.name)
                            return Row(team: t, logo: p?.image, wins: p?.wins.map { max(0, $0.rows.count - 1) }, winsYear: p?.winsYear)
                        }
                        next += 1
                    }
                    for await r in group {
                        out.append(r)
                        if next < teams.count {
                            let t = teams[next]
                            group.addTask {
                                let p = try? await CyclingPeople.team(t.name)
                                return Row(team: t, logo: p?.image, wins: p?.wins.map { max(0, $0.rows.count - 1) }, winsYear: p?.winsYear)
                            }
                            next += 1
                        }
                    }
                    return out
                }
                return rows.sorted { ($0.wins ?? -1, $1.team.name) > ($1.wins ?? -1, $0.team.name) }
            }) { rows in
                grid(rows)
            }
            Text("UCI WorldTeams from Wikipedia; wins from each team's season article.")
                .font(.caption2).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
        }
    }

    @ViewBuilder private func grid(_ rows: [Row]) -> some View {
        if rows.isEmpty {
            MessageCard(text: "The UCI WorldTeams are not available right now.")
        } else {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                ForEach(rows) { r in
                    NavigationLink(value: Route.cyclingTeam(r.team.name)) { TeamTile(name: r.team.name, country: r.team.country, logo: r.logo, wins: r.wins, winsYear: r.winsYear) }
                        .buttonStyle(.plain)
                }
            }
        }
    }
}

/// A WorldTeam on a card in its colour: logo, season wins, name.
private struct TeamTile: View {
    let name: String
    let country: String?
    let logo: URL?
    let wins: Int?
    let winsYear: Int?
    @State private var tint: String?

    var body: some View {
        let hex = RaceColors.team(name) ?? tint ?? "2a4a78"
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                TeamLogoBadge(name: name, logo: logo)
                Spacer(minLength: 4)
                if let wins {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("\(wins)").font(.score(28))
                        Text(winsLabel(wins)).font(.caption2).foregroundStyle(.white.opacity(0.75))
                    }
                }
            }
            Spacer(minLength: 0)
            Text(name).font(.subheadline.weight(.bold)).lineLimit(3).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
            if let country { Text(country).font(.caption).foregroundStyle(.white.opacity(0.75)) }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 136, alignment: .leading)
        .background(LinearGradient(colors: [Color(hex: hex), Color.deep(hex, 0.45)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(Rectangle())
        .task(id: logo) { if RaceColors.team(name) == nil, let logo { tint = await LogoTint.hex(logo) } }
    }

    /// "wins", or "wins 2025" when Wikipedia has no list for this season yet.
    private func winsLabel(_ n: Int) -> String {
        let word = n == 1 ? "win" : "wins"
        guard let winsYear, winsYear != Calendar.current.component(.year, from: Date()) else { return word }
        return "\(word) \(winsYear)"
    }
}

/// Team logo (looked up from the team page when not given), else initials.
struct TeamLogoBadge: View {
    let name: String
    let logo: URL?
    @State private var found: URL??

    var body: some View {
        CustomPhotoOr(kind: .team, name: name, size: 38) { lookedUp }
    }

    private var lookedUp: some View {
        let url = logo ?? (found ?? nil)
        return LogoView(url: url, fallback: name, size: 32)
            .padding(3)
            .background(Color.white.opacity(url == nil ? 0 : 0.9), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .frame(width: 38, height: 38)
            .task(id: name) {
                guard logo == nil, found == nil else { return }
                found = .some((try? await CyclingPeople.team(name))?.image)
            }
    }
}
