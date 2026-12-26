import ActivityKit
import BackgroundTasks
import Combine
import Foundation
import UIKit
import UserNotifications

// MARK: - Preferences

/// What to be told about a followed team, player, rider or competition.
struct AlertPrefs: Codable, Hashable {
    var reminder = true      // 15 minutes before start
    var start = true         // kick-off / tip-off / first pitch
    var scores = true        // goals, tries, runs (football, rugby, baseball)
    var periods = false      // half-time, end of quarter / period
    var final = true         // final result
    var liveActivity = true  // Lock Screen live score while playing
    /// No-spoiler mode: alerts without scores (also tells the push server).
    var hideScores: Bool? = nil

    /// On when it's on in either.
    func merged(with o: AlertPrefs) -> AlertPrefs {
        AlertPrefs(reminder: reminder || o.reminder, start: start || o.start, scores: scores || o.scores,
                   periods: periods || o.periods, final: final || o.final, liveActivity: liveActivity || o.liveActivity,
                   hideScores: hideScores ?? o.hideScores)
    }

    /// What a newly followed competition starts with. Formula 1 and cycling: starts and results.
    static func forCompetition(_ leagueId: String) -> AlertPrefs {
        if leagueId == "f1" || leagueId == "cycling" {
            return AlertPrefs(reminder: true, start: false, scores: false, periods: false, final: true, liveActivity: false)
        }
        return competitionDefault
    }

    static let competitionDefault = AlertPrefs(reminder: false, start: false, scores: false, periods: false, final: true, liveActivity: false)
}

/// One subscription: a team, player, rider or competition with its preferences.
/// Codable so a future push server can receive exactly this list.
struct AlertSubscription: Codable, Hashable {
    enum Kind: String, Codable { case team, competition, tennisPlayer, rider, match }
    let kind: Kind
    let leagueId: String
    let entityId: String
    let name: String
    let prefs: AlertPrefs
}

// MARK: - Backend (local now, push server later)

/// Where alerts come from. `LocalAlertBackend` does everything on the phone.
/// A future `RemoteAlertBackend` would upload the device token, subscriptions and
/// Live Activity push tokens to a server that sends APNs pushes in real time.
/// Swapping backends doesn't change preferences, UI or the Live Activity layout.
protocol AlertBackend {
    /// True when a server pushes updates (Live Activities then use push tokens).
    var deliversRemotely: Bool { get }
    func register(deviceToken: Data) async
    func sync(_ subscriptions: [AlertSubscription]) async
    func liveActivityStarted(gameId: String, leagueId: String, pushToken: Data?) async
}

struct LocalAlertBackend: AlertBackend {
    var deliversRemotely: Bool { false }
    func register(deviceToken: Data) async {}
    func sync(_ subscriptions: [AlertSubscription]) async {}
    func liveActivityStarted(gameId: String, leagueId: String, pushToken: Data?) async {}
}

// MARK: - Engine

@MainActor
final class AlertEngine: ObservableObject {
    static let shared = AlertEngine()
    static let refreshTaskId = "com.scoreline.refresh"

    /// Replace with a remote backend once a push server exists.
    var backend: AlertBackend = RemoteAlertBackend.shared.isConfigured ? RemoteAlertBackend.shared : LocalAlertBackend()

    @Published private(set) var authorized = false

    private var settingsWatch: AnyCancellable?

    /// Following, unfollowing or changing alerts is passed on a moment later, not at the next timer tick.
    private init() {
        let changes: [AnyPublisher<Void, Never>] = [
            store.$favorites.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            store.$alertPrefs.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            store.$followedCompetitions.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            store.$hiddenLeagues.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            store.$followedMatches.dropFirst().map { _ in () }.eraseToAnyPublisher(),
        ]
        settingsWatch = Publishers.MergeMany(changes)
            .debounce(for: .seconds(2), scheduler: DispatchQueue.main)
            .sink { _ in Task { @MainActor in await AlertEngine.shared.refresh() } }
    }

    private let snapshotKey = "alertSnapshot"
    private let store = AppStore.shared

    // MARK: Permission

    func refreshAuthorization() async {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        authorized = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
    }

    @discardableResult
    func requestPermission() async -> Bool {
        let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        authorized = ok
        return ok
    }

    // MARK: Subscriptions

    /// The master switches applied to one subscription's preferences.
    func effective(_ p: AlertPrefs) -> AlertPrefs {
        var p = p
        if !store.alertsEnabled { p.reminder = false; p.start = false; p.scores = false; p.periods = false; p.final = false }
        if !store.liveActivitiesEnabled { p.liveActivity = false }
        // A Lock Screen score would give the result away.
        if Spoilers.on { p.hideScores = true; p.scores = false; p.periods = false; p.liveActivity = false }
        return p
    }

    /// Called when a master switch changes: pushes the new state to the server and ends Live Activities if turned off.
    func masterSwitchesChanged() async {
        if !store.liveActivitiesEnabled {
            for a in Activity<ScoreActivityAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
            // Switching them back on starts them again.
            UserDefaults.standard.removeObject(forKey: startedKey)
        }
        await refresh()
    }

    var subscriptions: [AlertSubscription] {
        // Alerts for hidden (unfollowed) leagues pause; their settings stay saved.
        let hidden = store.hiddenLeagues
        var out: [AlertSubscription] = []
        var seen = Set<String>()
        for f in store.favorites where !hidden.contains(f.leagueId) {
            let kind: AlertSubscription.Kind = f.kind == .team ? .team : f.kind == .rider ? .rider : .tennisPlayer
            let prefs = effective(store.alertPrefs[f.id] ?? AlertPrefs())
            // A team counts in every competition it plays in (cups, Europe, other tournaments).
            let leagues = f.kind == .team ? TeamCompetitions.leagues(of: f) : [f.leagueId]
            for leagueId in leagues where seen.insert("\(kind.rawValue):\(leagueId):\(f.entityId)").inserted {
                out.append(AlertSubscription(kind: kind, leagueId: leagueId, entityId: f.entityId, name: f.name, prefs: prefs))
            }
        }
        for id in store.followedCompetitions {
            out.append(AlertSubscription(kind: .competition, leagueId: id, entityId: id, name: League.byId(id)?.name ?? id,
                                         prefs: effective(store.alertPrefs["league:\(id)"] ?? .forCompetition(id))))
        }
        for m in store.followedMatches {
            out.append(AlertSubscription(kind: .match, leagueId: m.leagueId, entityId: m.gameId, name: m.title,
                                         prefs: effective(store.alertPrefs["match:\(m.id)"] ?? AlertPrefs())))
        }
        // Tennis players and riders belong to the "atp" / "cycling" leagues.
        return out.filter { !hidden.contains($0.leagueId) }
    }

    // MARK: Refresh (foreground timer and background task)

    /// Checks followed games, posts notifications for changes, keeps Live Activities current
    /// and schedules start reminders.
    func refresh() async {
        // One check at a time: two at once would send the same alert twice.
        if refreshing { again = true; return }
        refreshing = true
        defer { refreshing = false }
        repeat {
            again = false
            await check()
        } while again && !Task.isCancelled
    }

    private var refreshing = false
    /// Something changed during a check: check once more.
    private var again = false

    private func check() async {
        // Every running Live Activity is kept current, also for games you don't follow.
        if backend.deliversRemotely { for a in Activity<ScoreActivityAttributes>.activities { observePushTokens(a) } }
        await refreshRunningActivities()
        await TeamCompetitions.update(store.favorites)
        let subs = subscriptions
        await backend.sync(subs)
        await pruneReminders(subs)
        await checkEvents(subs)
        guard !subs.isEmpty else {
            await endFinishedActivities()
            await WidgetSync.refreshGames()
            return
        }
        let (games, complete) = await watchedGames(subs)
        var snapshot = (UserDefaults.standard.dictionary(forKey: snapshotKey) as? [String: String]) ?? [:]
        for (game, prefs) in games {
            let key = "\(game.state.rawValue)|\(game.home.score ?? "")|\(game.away.score ?? "")|\(game.statusText)"
            // The push server sends these alerts for ESPN leagues once it is registered.
            let pushed = backend.deliversRemotely && RemoteAlertBackend.path(for: game.league) != nil
            if let old = snapshot[game.id], old != key, authorized, !pushed {
                await notifyChanges(game: game, old: old, prefs: prefs)
            }
            snapshot[game.id] = key
            if prefs.liveActivity { await updateLiveActivity(for: game, autoStart: true) }
        }
        // Keep the snapshot small (but not when a league didn't load: its scores are compared next time).
        if complete {
            let ids = Set(games.map(\.0.id))
            snapshot = snapshot.filter { ids.contains($0.key) }
        }
        UserDefaults.standard.set(snapshot, forKey: snapshotKey)
        await scheduleReminders(games)
        await endFinishedActivities()
        await WidgetSync.refreshGames()
    }

    /// Today's (and soon-starting) games for followed teams and competitions, with the prefs that apply.
    /// `complete` is false when a league couldn't be loaded.
    private func watchedGames(_ subs: [AlertSubscription]) async -> (games: [(Game, AlertPrefs)], complete: Bool) {
        var byLeague: [String: [AlertSubscription]] = [:]
        for s in subs where s.kind == .team || s.kind == .competition || s.kind == .match { byLeague[s.leagueId, default: []].append(s) }
        let leagues = byLeague.keys.compactMap { League.byId($0) }.filter(\.isTeamSport)
        let loaded = await Self.games(of: leagues.map { ($0, Date()) })
        var out: [(Game, AlertPrefs)] = []
        for (leagueId, list) in byLeague {
            for g in loaded[leagueId] ?? [] where abs(g.date.timeIntervalSinceNow) < 86_400 * 1.5 {
                let teams = list.filter { $0.kind == .team && ($0.entityId == g.home.id || $0.entityId == g.away.id) }.map(\.prefs)
                let single = list.filter { $0.kind == .match && $0.entityId == g.id }.map(\.prefs)
                // Following both teams (or also the match itself): whatever is on for any of them.
                let mine = teams + single
                if let first = mine.first {
                    out.append((g, mine.dropFirst().reduce(first) { $0.merged(with: $1) }))
                } else if let competition = list.first(where: { $0.kind == .competition }) {
                    out.append((g, competition.prefs))
                }
            }
        }
        return (out, loaded.count == leagues.count)
    }

    /// The games around a day for several leagues, side by side; a league that failed is left out.
    private nonisolated static func games(of wanted: [(League, Date)]) async -> [String: [Game]] {
        await withTaskGroup(of: (String, [Game]?).self) { group -> [String: [Game]] in
            for (league, date) in wanted {
                group.addTask {
                    // The day before (late games), the day itself and the next.
                    let cal = Calendar.current
                    let day = cal.startOfDay(for: date)
                    let days = [-1, 0, 1].compactMap { cal.date(byAdding: .day, value: $0, to: day) }
                    return (league.id, try? await GameFeed.days(league, days))
                }
            }
            var out: [String: [Game]] = [:]
            for await (id, games) in group { if let games { out[id] = games } }
            return out
        }
    }

    private func notifyChanges(game g: Game, old: String, prefs: AlertPrefs) async {
        let parts = old.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 4 else { return }
        let oldState = parts[0], oldHome = parts[1], oldAway = parts[2], oldStatus = parts[3]
        let l = g.ordered.left, r = g.ordered.right
        let line = "\(l.short) \(l.score ?? "0")–\(r.score ?? "0") \(r.short)"
        let fam = g.league.family

        if oldState == "pre" && g.state == .live && prefs.start {
            await post(id: "start-\(g.id)", title: "\(l.short) vs \(r.short)", body: "Started · \(g.league.name)",
                       url: g.deepLink, logos: [l.logo, r.logo])
        }
        // Only a score that went up is news: one that goes down is a goal ruled out again.
        let homeUp = (Int(g.home.score ?? "") ?? 0) > (Int(oldHome) ?? 0)
        let awayUp = (Int(g.away.score ?? "") ?? 0) > (Int(oldAway) ?? 0)
        if oldState == "in" && g.state == .live && prefs.scores && fam != .basketball && (homeUp || awayUp) {
            let team = homeUp && awayUp ? "\(l.short) & \(r.short)" : homeUp ? g.home.short : g.away.short
            let detail = g.scorers.last?.text ?? g.events.last.map { "\($0.kind) · \($0.player) \($0.minute)" }
            let emoji = fam == .soccer ? "⚽ " : fam == .rugby ? "🏉 " : fam == .baseball ? "⚾ " : ""
            let scored = homeUp && awayUp ? [l.logo, r.logo] : [homeUp ? g.home.logo : g.away.logo]
            await post(id: "score-\(g.id)-\(g.home.score ?? "")-\(g.away.score ?? "")",
                 title: "\(emoji)\(team) score\(homeUp && awayUp ? "" : "s")\(fam == .soccer ? "!" : "")",
                 body: [line, detail].compactMap { $0 }.joined(separator: " · "), url: g.deepLink, logos: scored)
        }
        if g.state == .live && prefs.periods && oldStatus != g.statusText {
            let s = g.statusText.lowercased()
            if s == "ht" || s.contains("half") || s.hasPrefix("end of") {
                await post(id: "period-\(g.id)-\(g.statusText)", title: g.statusText == "HT" ? "Half-time" : g.statusText, body: line,
                           url: g.deepLink, logos: [l.logo, r.logo])
            }
        }
        if oldState != "post" && g.state == .post && prefs.final {
            if prefs.hideScores == true {
                await post(id: "final-\(g.id)", title: "\(l.short) v \(r.short) is over", body: g.league.name, url: g.deepLink, logos: [l.logo, r.logo])
                return
            }
            let ls = Int(l.score ?? "") ?? 0, rs = Int(r.score ?? "") ?? 0
            let title = ls == rs ? "Full time" : ls > rs ? "\(l.short) win \(ls)–\(rs)" : "\(r.short) win \(rs)–\(ls)"
            await post(id: "final-\(g.id)", title: title, body: "\(line) · \(g.league.name)", url: g.deepLink, logos: [l.logo, r.logo])
        }
    }

    /// The team logos as the notification's picture.
    private func attachLogos(_ urls: [URL?], to content: UNMutableNotificationContent) async {
        var images: [UIImage] = []
        for url in urls.compactMap({ $0 }) {
            if let image = await ImageStore.shared.image(url) { images.append(image) }
        }
        NotificationArt.attach(images, to: content)
    }

    func post(id: String, title: String, body: String, url: String? = nil, logos: [URL?] = []) async {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        c.threadIdentifier = "scores"
        if let url { c.userInfo = ["url": url] }
        await attachLogos(logos, to: c)
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: nil))
    }

    /// Removes reminders for teams and competitions you no longer want to be reminded of.
    private func pruneReminders(_ subs: [AlertSubscription]) async {
        let center = UNUserNotificationCenter.current()
        let stale = await center.pendingNotificationRequests().filter { request in
            guard request.identifier.hasPrefix("reminder-") else { return false }
            let info = request.content.userInfo
            // Reminders from older versions don't say what they're for: they are scheduled again if still wanted.
            guard let league = info["league"] as? String, let teams = info["teams"] as? [String] else { return true }
            return !subs.contains { s in
                s.prefs.reminder && s.leagueId == league
                    && (s.kind == .competition || teams.contains(s.entityId)
                        || (s.kind == .match && request.identifier == "reminder-\(s.entityId)"))
            }
        }
        center.removePendingNotificationRequests(withIdentifiers: stale.map(\.identifier))
    }

    /// "Starts in 15 minutes" reminders, scheduled ahead so they're on time even when the app is closed.
    private func scheduleReminders(_ games: [(Game, AlertPrefs)]) async {
        guard authorized else { return }
        let center = UNUserNotificationCenter.current()
        let requests = await center.pendingNotificationRequests()
        let pending = Set(requests.map(\.identifier))
        var times: [String: Date] = [:]
        for r in requests { times[r.identifier] = (r.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() }
        if !store.alertsEnabled {
            center.removePendingNotificationRequests(withIdentifiers: pending.filter { $0.hasPrefix("reminder-") })
            return
        }
        // A game that has been called off needs no reminder.
        center.removePendingNotificationRequests(withIdentifiers: games.filter { $0.0.isCalledOff }.map { "reminder-\($0.0.id)" })
        for (g, prefs) in games where prefs.reminder && g.state == .pre && !g.isCalledOff {
            let fire = g.date.addingTimeInterval(-15 * 60)
            let id = "reminder-\(g.id)"
            guard fire > Date() else { continue }
            // Already set, unless the game has been moved since.
            if let set = times[id], abs(set.timeIntervalSince(fire)) < 90 { continue }
            let c = UNMutableNotificationContent()
            c.title = "\(g.ordered.left.short) vs \(g.ordered.right.short)"
            c.body = "Starts in 15 minutes · \(g.league.name)"
            c.sound = .default
            c.userInfo = ["url": g.deepLink, "league": g.leagueId, "teams": [g.home.id, g.away.id]]
            await attachLogos([g.ordered.left.logo, g.ordered.right.logo], to: c)
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            try? await center.add(UNNotificationRequest(identifier: id, content: c,
                                                         trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }

    // MARK: Live Activities

    static func attributes(for g: Game) async -> ScoreActivityAttributes {
        var a = ScoreActivityAttributes(gameId: g.id, leagueId: g.leagueId, leagueName: g.league.name,
                                        homeName: g.home.short, homeAbbr: g.home.abbr, homeColor: g.home.tintHex ?? "444444",
                                        awayName: g.away.short, awayAbbr: g.away.abbr, awayColor: g.away.tintHex ?? "444444",
                                        start: g.date, homeFirst: g.league.family == .soccer || g.league.family == .rugby)
        // The Live Activity can't download images: small PNGs travel with it.
        a.homeLogo = await logoData(g.home.logo)
        a.awayLogo = await logoData(g.away.logo)
        // With the App Group the extension reads full-size logo files instead.
        a.homeLogoFile = await shareLogo(g.home.logo)
        a.awayLogoFile = await shareLogo(g.away.logo)
        a.countsUp = g.league.family == .soccer
        return a
    }

    /// Saves a 320 px copy of the logo in the shared App Group folder; returns its file name (nil without the App Group).
    static func shareLogo(_ url: URL?) async -> String? {
        guard let url, let dir = SharedStore.directory else { return nil }
        let name = SharedStore.logoName(for: url)
        if FileManager.default.fileExists(atPath: dir.appendingPathComponent(name).path) { return name }
        var image: UIImage?
        for u in LogoURL.candidates(url) { if let i = await ImageStore.shared.image(u) { image = i; break } }
        guard let image, let png = await Task.detached(operation: { logoPNG(image, side: 320, levels: 0) }).value, SharedStore.saveLogo(png, name: name) else { return nil }
        return name
    }

    /// A logo shrunk to a small PNG (under ~1.2 KB, so the activity stays within its size limit).
    /// Detailed crests are first tried at full colour, then with fewer colour levels (which makes the PNG
    /// compress much better), then smaller; the first combination that fits wins.
    static func logoData(_ url: URL?) async -> Data? {
        let candidates = LogoURL.candidates(url)
        var image: UIImage?
        for u in candidates { if let i = await ImageStore.shared.image(u) { image = i; break } }
        guard let image else { return nil }
        // Up to 35 attempts: not on the main thread.
        return await Task.detached(priority: .userInitiated) { () -> Data? in
            for side in [44, 40, 36, 32, 28, 24, 20] {
                for levels in [0, 8, 6, 4, 3] {
                    if let png = logoPNG(image, side: side, levels: levels), png.count <= 1_200 { return png }
                }
            }
            return nil
        }.value
    }

    /// The logo centred in a `side` x `side` square, optionally with each colour channel reduced to `levels` steps (0 = unchanged).
    private nonisolated static func logoPNG(_ image: UIImage, side: Int, levels: Int) -> Data? {
        let size = CGSize(width: side, height: side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let drawn = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let s = image.size
            let k = min(size.width / max(s.width, 1), size.height / max(s.height, 1))
            let w = s.width * k, h = s.height * k
            image.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
        }
        guard levels > 1, let cg = drawn.cgImage else { return drawn.pngData() }
        let bytesPerRow = side * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * side)
        guard let ctx = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return drawn.pngData() }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        let step = 255.0 / Double(levels - 1)
        var i = 0
        while i < pixels.count {
            // Transparent pixels all become the same value; the rest snap to a few levels (alpha to fully opaque or clear).
            if pixels[i + 3] < 96 {
                pixels[i] = 0; pixels[i + 1] = 0; pixels[i + 2] = 0; pixels[i + 3] = 0
            } else {
                for c in 0..<3 {
                    let v = Double(pixels[i + c]) / 255.0 * Double(pixels[i + 3] == 0 ? 1 : 255) / Double(pixels[i + 3])
                    let snapped = (min(v, 1.0) * 255.0 / step).rounded() * step
                    pixels[i + c] = UInt8(max(0, min(255, snapped)))
                }
                pixels[i + 3] = 255
            }
            i += 4
        }
        guard let out = ctx.makeImage() else { return drawn.pngData() }
        return UIImage(cgImage: out).pngData()
    }

    static func content(for g: Game) -> ScoreActivityAttributes.ContentState {
        let last = g.scorers.last.map { "⚽ \($0.text)" } ?? g.events.last.map { "\($0.kind): \($0.player) \($0.minute)" }
        var clockStart: Date?
        // Football: "67'" -> the clock keeps counting from 67:00 between updates.
        if g.league.family == .soccer, g.state == .live,
           let first = g.statusText.first, first.isNumber {
            // "45'+2'": the added minutes count too.
            let m = g.statusText.split(whereSeparator: { !$0.isNumber }).prefix(2).reduce(0) { $0 + (Int($1) ?? 0) }
            clockStart = Date().addingTimeInterval(-Double(m) * 60)
        }
        return .init(homeScore: g.home.score ?? "0", awayScore: g.away.score ?? "0",
                     status: g.state == .post ? "Final" : g.statusText, state: g.state.rawValue, lastEvent: last,
                     updatedAt: Date(), clockStart: clockStart)
    }

    func activity(for gameId: String) -> Activity<ScoreActivityAttributes>? {
        Activity<ScoreActivityAttributes>.activities.first { $0.attributes.gameId == gameId }
    }

    /// Starts (if allowed) or updates the Live Activity for a game.
    func updateLiveActivity(for g: Game, autoStart: Bool) async {
        let state = Self.content(for: g)
        if let a = activity(for: g.id) {
            if g.state == .post || g.isCalledOff {
                await a.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .after(Date().addingTimeInterval(15 * 60)))
            } else {
                await a.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(10 * 60)))
            }
            return
        }
        guard autoStart, !g.isCalledOff, g.state == .live || (g.state == .pre && g.date.timeIntervalSinceNow < 15 * 60) else { return }
        // Started by itself only once per game: one you stopped or swiped away stays gone.
        guard !startedGames.contains(g.id) else { return }
        _ = await startActivity(for: g)
    }

    private let startedKey = "liveActivityGames"
    private var startedGames: [String] { UserDefaults.standard.stringArray(forKey: startedKey) ?? [] }
    /// Games whose activity is being set up (loading logos takes a moment).
    private var starting = Set<String>()

    @discardableResult
    func startActivity(for g: Game) async -> Bool {
        guard ActivityAuthorizationInfo().areActivitiesEnabled, activity(for: g.id) == nil, g.state != .post, !g.isCalledOff,
              starting.insert(g.id).inserted else { return false }
        defer { starting.remove(g.id) }
        let attrs = await Self.attributes(for: g)
        do {
            let a = try Activity.request(attributes: attrs,
                                         content: ActivityContent(state: Self.content(for: g), staleDate: Date().addingTimeInterval(10 * 60)),
                                         pushType: backend.deliversRemotely ? .token : nil)
            UserDefaults.standard.set(Array((startedGames.filter { $0 != g.id } + [g.id]).suffix(100)), forKey: startedKey)
            if backend.deliversRemotely { observePushTokens(a) }
            return true
        } catch {
            return false
        }
    }

    private var observed = Set<String>()

    /// Sends each Live Activity's push token to the push server (once per activity).
    private func observePushTokens(_ a: Activity<ScoreActivityAttributes>) {
        guard observed.insert(a.id).inserted else { return }
        let gameId = a.attributes.gameId, leagueId = a.attributes.leagueId
        Task {
            for await token in a.pushTokenUpdates { await backend.liveActivityStarted(gameId: gameId, leagueId: leagueId, pushToken: token) }
        }
    }

    func stopActivity(gameId: String) async {
        for a in Activity<ScoreActivityAttributes>.activities where a.attributes.gameId == gameId {
            await a.end(nil, dismissalPolicy: .immediate)
        }
    }

    /// Re-reads the games of all running Live Activities and updates them.
    func refreshRunningActivities() async {
        let running = Activity<ScoreActivityAttributes>.activities
        guard !running.isEmpty else { return }
        // Each league once, however many of its games are on the Lock Screen.
        var wanted: [String: (League, Date)] = [:]
        for a in running {
            if let league = League.byId(a.attributes.leagueId) { wanted[league.id] = (league, a.attributes.start) }
        }
        let loaded = await Self.games(of: Array(wanted.values))
        for a in running {
            if let g = loaded[a.attributes.leagueId]?.first(where: { $0.id == a.attributes.gameId }) {
                await updateLiveActivity(for: g, autoStart: false)
            }
        }
    }

    private func endFinishedActivities() async {
        for a in Activity<ScoreActivityAttributes>.activities where a.content.state.state == "post" || a.attributes.start < Date().addingTimeInterval(-6 * 3600) {
            await a.end(nil, dismissalPolicy: .after(Date().addingTimeInterval(15 * 60)))
        }
    }

    // MARK: Background refresh

    /// iOS decides when this actually runs (typically every 15–60 minutes).
    nonisolated static func scheduleBackgroundRefresh() {
        let req = BGAppRefreshTaskRequest(identifier: refreshTaskId)
        // Sooner while a Live Activity is running (iOS still decides the real time).
        let live = !Activity<ScoreActivityAttributes>.activities.isEmpty
        req.earliestBeginDate = Date().addingTimeInterval(live ? 4 * 60 : 15 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }
}

extension Game {
    /// Link that opens this game inside the app (notifications and Live Activities).
    var deepLink: String { "scoreline://game/\(leagueId)/\(id)" }
}
