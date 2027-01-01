import SwiftUI
import UIKit

/// Resolves navigation routes to screens.
struct RouteView: View {
    let route: Route
    var body: some View {
        content.onAppear { CrashLog.crumb("Open \(Self.describe(route))") }
    }

    static func describe(_ r: Route) -> String {
        switch r {
        case .team(let l, let t): return "team \(l)/\(t)"
        case .player(let l, let p): return "player \(l)/\(p)"
        case .tennisPlayer(_, let n): return "tennis player \(n)"
        case .rider(let n): return "rider \(n)"
        case .cyclingRace(let r): return "race \(r.name)"
        case .cyclingTeam(let n): return "cycling team \(n)"
        case .favorites: return "My Teams"
        case .game(let g): return "game \(g.leagueId)/\(g.id)"
        case .tournament(let t): return "tournament \(t.name)"
        case .nbaCup: return "NBA Cup"
        case .league(let id): return "league \(id)"
        case .wiki(_, let n): return "page \(n)"
        case .f1Driver(let d): return "driver \(d.name)"
        }
    }

    @ViewBuilder private var content: some View {
        switch route {
        case .team(let leagueId, let teamId):
            TeamView(leagueId: leagueId, teamId: teamId)
        case .player(let leagueId, let playerId):
            PlayerView(leagueId: leagueId, playerId: playerId)
        case .tennisPlayer(let id, let name):
            TennisPlayerView(id: id, name: name)
        case .rider(let name):
            RiderPageView(name: name)
        case .cyclingRace(let race):
            RaceView(race: race)
        case .cyclingTeam(let name):
            CyclingTeamView(name: name)
        case .favorites:
            FavoritesView()
        case .game(let game):
            GameDetailView(game: game, embedded: true)
        case .tournament(let t):
            TournamentView(t: t)
        case .f1Driver(let driver):
            F1DriverPage(ref: driver)
        case .nbaCup:
            NBACupView()
        case .league(let id):
            LeagueScreen(league: League.byId(id) ?? League.all[0])
                .environment(\.pageColor, (League.byId(id) ?? League.all[0]).color)
        case .wiki(let title, let name):
            ScrollView {
                WikiEventView(title: title).padding(16)
            }
            .background(PageBackground(color: "1d428a"))
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
        }
    }
}

enum AppVersion {
    static var display: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}
