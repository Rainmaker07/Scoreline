import SwiftUI
import UIKit

/// User preferences persisted in UserDefaults: favourites, league order, hidden leagues.
final class AppStore: ObservableObject {
    static let shared = AppStore()

    @Published var favorites: [Favorite] { didSet { save(favorites, "favorites") } }
    @Published var leagueOrder: [String] { didSet { visibleCache = nil; save(leagueOrder, "leagueOrder") } }
    @Published var hiddenLeagues: Set<String> { didSet { visibleCache = nil; save(hiddenLeagues.sorted(), "hiddenLeagues") } }
    /// Leagues left out of the News tab (league ids).
    @Published var newsHidden: Set<String> { didSet { save(newsHidden.sorted(), "newsHidden") } }
    /// Notification / Live Activity preferences, keyed by Favorite.id or "league:<id>".
    @Published var alertPrefs: [String: AlertPrefs] { didSet { save(alertPrefs, "alertPrefs") } }
    /// Competitions followed for alerts (league ids).
    @Published var followedCompetitions: Set<String> { didSet { save(followedCompetitions.sorted(), "followedCompetitions") } }

    /// Single matches followed for alerts.
    @Published var followedMatches: [FollowedMatch] { didSet { save(followedMatches, "followedMatches") } }

    /// Master switches (per device): all alert notifications, and Live Activities started automatically.
    @Published var alertsEnabled: Bool { didSet { UserDefaults.standard.set(alertsEnabled, forKey: "alertsEnabled") } }
    @Published var liveActivitiesEnabled: Bool { didSet { UserDefaults.standard.set(liveActivitiesEnabled, forKey: "liveActivitiesEnabled") } }

    private init() {
        alertsEnabled = UserDefaults.standard.object(forKey: "alertsEnabled") as? Bool ?? true
        liveActivitiesEnabled = UserDefaults.standard.object(forKey: "liveActivitiesEnabled") as? Bool ?? true
        // Follows of leagues that were taken out of the app go with them.
        let stored: [Favorite] = Self.load("favorites") ?? []
        favorites = stored.filter { $0.league != nil }
        let order: [String] = Self.load("leagueOrder") ?? League.all.map(\.id)
        // Add leagues introduced after the user saved an order.
        leagueOrder = order.filter { League.byId($0) != nil } + League.all.map(\.id).filter { !order.contains($0) }
        hiddenLeagues = Set(Self.load("hiddenLeagues") ?? [String]())
        newsHidden = Set(Self.load("newsHidden") ?? [String]())
        alertPrefs = Self.load("alertPrefs") ?? [:]
        followedCompetitions = Set(Self.load("followedCompetitions") ?? [String]()).filter { League.byId($0) != nil }
        // Old matches drop off the list.
        let kept: [FollowedMatch] = Self.load("followedMatches") ?? []
        followedMatches = kept.filter { League.byId($0.leagueId) != nil && $0.date > Date().addingTimeInterval(-2 * 86_400) }
    }

    /// Takes a value that arrived from iCloud (already stored in UserDefaults).
    func applyRemote(_ key: String) {
        switch key {
        case "favorites": take(Self.load(key), \.favorites)
        case "leagueOrder":
            let order: [String]? = Self.load(key)
            take(order.map { o in o.filter { League.byId($0) != nil } + League.all.map(\.id).filter { !o.contains($0) } }, \.leagueOrder)
        case "hiddenLeagues": take(Self.loadSet(key), \.hiddenLeagues)
        case "newsHidden": take(Self.loadSet(key), \.newsHidden)
        case "alertPrefs": take(Self.load(key), \.alertPrefs)
        case "followedMatches": take(Self.load(key), \.followedMatches)
        case "followedCompetitions": take(Self.loadSet(key), \.followedCompetitions)
        default: break
        }
    }

    /// Only a real change is assigned: every assignment redraws the app, saves and reloads the widgets.
    private func take<T: Equatable>(_ new: T?, _ path: ReferenceWritableKeyPath<AppStore, T>) {
        guard let new, new != self[keyPath: path] else { return }
        self[keyPath: path] = new
    }

    private static func loadSet(_ key: String) -> Set<String>? {
        let list: [String]? = load(key)
        return list.map(Set.init)
    }

    /// Read many times per redraw: kept until the order, the hidden list, the seasonal switch or the day changes.
    private var visibleCache: (seasonal: Bool, day: Date, list: [League])?

    var visibleLeagues: [League] {
        let seasonal = UserDefaults.standard.object(forKey: "hideSeasonal") as? Bool ?? true
        let day = Calendar.current.startOfDay(for: Date())
        if let c = visibleCache, c.seasonal == seasonal, c.day == day { return c.list }
        let list = leagueOrder.compactMap(League.byId).filter { !hiddenLeagues.contains($0.id) && !(seasonal && $0.nextEdition() != nil) }
        visibleCache = (seasonal, day, list)
        return list
    }

    var orderedLeagues: [League] { leagueOrder.compactMap(League.byId) }

    // MARK: Favourites

    func isFavorite(league: String, id: String, kind: Favorite.Kind = .team) -> Bool {
        stored(Favorite(kind: kind, leagueId: league, entityId: id, name: "", abbr: "", logo: nil)) != nil
    }

    /// The saved favourite for this team or player; a team counts in any of its competitions.
    func stored(_ f: Favorite) -> Favorite? {
        if f.kind == .team { return favorites.first { $0.kind == .team && $0.teamKey == f.teamKey } }
        return favorites.first { $0.id == f.id }
    }

    func toggle(_ f: Favorite) {
        if let old = stored(f) {
            favorites.removeAll { $0.id == old.id }
        } else {
            favorites.append(f)
            Task { @MainActor in UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
        }
    }

    func favoriteTeamIds(_ leagueId: String) -> Set<String> {
        let group = League.byId(leagueId)?.teamGroup ?? leagueId
        return Set(favorites.filter { $0.kind == .team && ($0.league?.teamGroup ?? $0.leagueId) == group }.map(\.entityId))
    }

    /// Keys of every followed team (see `League.teamKey`).
    var followedTeamKeys: Set<String> { Set(favorites.filter { $0.kind == .team }.map(\.teamKey)) }

    func favoriteNames(kind: Favorite.Kind) -> Set<String> {
        Set(favorites.filter { $0.kind == kind }.map { $0.name.lowercased() })
    }

    // MARK: Single matches

    func isFollowing(match g: Game) -> Bool { followedMatches.contains { $0.gameId == g.id && $0.leagueId == g.leagueId } }

    func toggle(match g: Game) {
        if isFollowing(match: g) {
            followedMatches.removeAll { $0.gameId == g.id && $0.leagueId == g.leagueId }
        } else {
            followedMatches.append(FollowedMatch(leagueId: g.leagueId, gameId: g.id, date: g.date,
                                                 title: "\(g.ordered.left.short) v \(g.ordered.right.short)"))
            Task { @MainActor in
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                await AlertEngine.shared.requestPermission()
            }
        }
    }

    // MARK: Persistence

    private func save<T: Encodable>(_ value: T, _ key: String) {
        // Sorted keys: the same settings always give the same bytes.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        if let data = try? encoder.encode(value), data != UserDefaults.standard.data(forKey: key) {
            UserDefaults.standard.set(data, forKey: key)
            CloudSync.push(key, data)
            if key == "hiddenLeagues" { TeamCompetitions.forget() }
            if key == "favorites" || key == "hiddenLeagues" { Task { @MainActor in await WidgetSync.refresh() } }
        }
    }

    private static func load<T: Decodable>(_ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}

struct FollowedMatch: Codable, Hashable, Identifiable {
    var id: String { "\(leagueId):\(gameId)" }
    let leagueId: String
    let gameId: String
    let date: Date
    let title: String
}

/// Navigation destinations shared by every screen.
enum Route: Hashable {
    case team(leagueId: String, teamId: String)
    case player(leagueId: String, playerId: String)
    case tennisPlayer(id: String, name: String)
    case rider(name: String)
    case favorites
    case game(Game)
    case tournament(TournamentSummary)
    case wiki(title: String, name: String)
    case league(String)
    case nbaCup
    case cyclingRace(WTRace)
    case cyclingTeam(String)
    case f1Driver(F1.DriverRef)
}
