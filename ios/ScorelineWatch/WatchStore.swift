import SwiftUI
import UserNotifications
import WatchConnectivity
import WatchKit
import WidgetKit

enum WatchRoute: Hashable {
    case league(String)
    case table(leagueId: String, teams: [String])
    case game(Game)
    /// A game opened from a complication or a notification.
    case link(leagueId: String, gameId: String, date: Date?)
}

/// The teams and leagues chosen on the iPhone, and the games of those teams.
@MainActor
final class WatchStore: ObservableObject {
    static let shared = WatchStore()

    @Published private(set) var favorites: [Favorite]
    @Published private(set) var leagueIds: [String]
    @Published private(set) var competitions: [String]
    @Published private(set) var games: [Game] = []
    @Published private(set) var today: [String: [Game]] = [:]
    @Published private(set) var loaded = false
    @Published var path: [WatchRoute] = []

    private let defaults = UserDefaults.standard

    private init() {
        let saved = defaults.data(forKey: "favorites").flatMap { try? JSONDecoder().decode([Favorite].self, from: $0) }
        favorites = saved ?? []
        leagueIds = defaults.stringArray(forKey: "leagues") ?? League.all.filter(\.isTeamSport).map(\.id)
        competitions = defaults.stringArray(forKey: "competitions") ?? []
        // Example teams for the simulator screenshots in the GitHub build.
        if defaults.bool(forKey: "watchDemo") {
            favorites = [
                Favorite(leagueId: "nba", entityId: "13", name: "Los Angeles Lakers", abbr: "LAL", logo: nil),
                Favorite(leagueId: "bl1", entityId: "132", name: "FC Bayern München", abbr: "FCB", logo: nil),
                Favorite(leagueId: "epl", entityId: "359", name: "Arsenal", abbr: "ARS", logo: nil),
            ]
        }
    }

    var leagues: [League] { leagueIds.compactMap(League.byId) }

    /// Shown under "Today": the leagues of your teams, then the competitions you follow.
    var todayLeagues: [League] {
        var ids: [String] = []
        for id in favorites.map(\.leagueId) + competitions where !ids.contains(id) { ids.append(id) }
        if ids.isEmpty { ids = Array(leagueIds.prefix(3)) }
        return ids.prefix(5).compactMap(League.byId).filter(\.isTeamSport)
    }

    var anyLive: Bool {
        games.contains { $0.state == .live } || today.values.contains { list in list.contains { $0.state == .live } }
    }

    /// Today's games of the leagues on the first page.
    func loadToday() async {
        let leagues = todayLeagues
        // Side by side; shown together, and only when something changed.
        let fresh = await withTaskGroup(of: (String, [Game]?).self) { group -> [String: [Game]] in
            for league in leagues {
                group.addTask { (league.id, try? await GameFeed.load(league, tab: .today)) }
            }
            var out: [String: [Game]] = [:]
            for await (id, list) in group { if let list { out[id] = list } }
            return out
        }
        var next = today
        for (id, list) in fresh { next[id] = WatchLeague.sorted(list) }
        if next != today { today = next }
    }

    /// New settings from the iPhone.
    func apply(favorites data: Data?, leagues: [String]?, competitions: [String]?) {
        if let data, let list = try? JSONDecoder().decode([Favorite].self, from: data) {
            defaults.set(data, forKey: "favorites")
            if list != favorites {
                favorites = list
                Task { await load() }
            }
        }
        if let leagues { defaults.set(leagues, forKey: "leagues"); if leagues != leagueIds { leagueIds = leagues } }
        if let competitions { defaults.set(competitions, forKey: "competitions"); if competitions != self.competitions { self.competitions = competitions } }
    }

    func load() async {
        let teams = favorites
        guard !teams.isEmpty else {
            games = []
            loaded = true
            WidgetShare.saveGames([])
            WidgetCenter.shared.reloadAllTimelines()
            return
        }
        if games.isEmpty {
            // What the watch already has, while the fresh scores load.
            let saved = await HTTP.$savedOnly.withValue(true, operation: { await MyTeams.load(teams) })
            if teams == favorites && !saved.isEmpty { games = saved }
        }
        let fresh = await MyTeams.load(teams)
        guard teams == favorites else { return }
        loaded = true
        // Offline: keep what is there.
        guard !fresh.isEmpty else { return }
        if fresh != games { games = fresh }
        await share(fresh)
    }

    /// Writes the games and their logos for the complications.
    private func share(_ games: [Game]) async {
        var list: [WidgetGameData] = []
        for g in games.prefix(12) {
            let left = await Self.logoFile(g.ordered.left.logo), right = await Self.logoFile(g.ordered.right.logo)
            list.append(Snapshot.make(g, leftLogo: left, rightLogo: right))
        }
        guard list != WidgetShare.loadGames() else { return }
        WidgetShare.saveGames(list)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func logoFile(_ url: URL?) async -> String? {
        guard let url, let dir = SharedStore.directory else { return nil }
        let name = SharedStore.logoName(for: url)
        if FileManager.default.fileExists(atPath: dir.appendingPathComponent(name).path) { return name }
        for candidate in LogoURL.candidates(url) {
            if let image = await ImageStore.shared.image(candidate), let png = image.pngData() {
                return SharedStore.saveLogo(png, name: name) ? name : nil
            }
        }
        return nil
    }

    /// scoreline://game/<league>/<id>
    func open(_ url: URL) {
        guard url.scheme == "scoreline", url.host() == "game" else { return }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 2 else { return }
        if let g = games.first(where: { $0.leagueId == parts[0] && $0.id == parts[1] }) {
            path = [.game(g)]
        } else {
            let known = WidgetShare.loadGames().first { $0.leagueId == parts[0] && $0.id == parts[1] }
            path = [.link(leagueId: parts[0], gameId: parts[1], date: known?.date)]
        }
    }
}

/// Settings from the iPhone, background refresh and taps on notifications.
final class WatchDelegate: NSObject, WKApplicationDelegate, WCSessionDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching() {
        UNUserNotificationCenter.current().delegate = self
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
        Self.scheduleRefresh()
    }

    /// watchOS decides when this really runs.
    static func scheduleRefresh() {
        WKApplication.shared().scheduleBackgroundRefresh(withPreferredDate: Date().addingTimeInterval(30 * 60), userInfo: nil) { _ in }
    }

    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            if task is WKApplicationRefreshBackgroundTask {
                Task { @MainActor in
                    await WatchStore.shared.load()
                    WatchDelegate.scheduleRefresh()
                    task.setTaskCompletedWithSnapshot(false)
                }
            } else if task is WKWatchConnectivityRefreshBackgroundTask {
                // The session delivers the settings within a moment.
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    task.setTaskCompletedWithSnapshot(false)
                }
            } else {
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }

    nonisolated private func apply(_ context: [String: Any]) {
        guard !context.isEmpty else { return }
        let favorites = context["favorites"] as? Data
        let leagues = context["leagues"] as? [String], competitions = context["competitions"] as? [String]
        // Kept in the iPhone's format, for `League.removed`.
        if let removed = context["removed"] as? [String], let data = try? JSONEncoder().encode(removed) {
            UserDefaults.standard.set(data, forKey: "hiddenLeagues")
        }
        Task { @MainActor in WatchStore.shared.apply(favorites: favorites, leagues: leagues, competitions: competitions) }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        apply(session.receivedApplicationContext)
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        apply(applicationContext)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let s = response.notification.request.content.userInfo["url"] as? String, let url = URL(string: s) {
            Task { @MainActor in WatchStore.shared.open(url) }
        }
        completionHandler()
    }
}
