import Foundation
import UIKit
import UserNotifications

/// A link waiting to be opened (a notification tapped while the app was closed arrives before the UI exists).
@MainActor
final class DeepLink: ObservableObject {
    static let shared = DeepLink()
    @Published var url: URL?
}

/// Receives the APNs device token so the push server can reach this iPhone.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        application.registerForRemoteNotifications()
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// Tapping a notification opens the match it was about.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        if let s = info["url"] as? String, let url = URL(string: s) {
            Task { @MainActor in DeepLink.shared.url = url }
        }
        completionHandler()
    }

    /// In the foreground notifications stay silent, as before.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([])
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in
            let engine = AlertEngine.shared
            await engine.backend.register(deviceToken: deviceToken)
            // The first time, the subscriptions were waiting for this token.
            await engine.backend.sync(engine.subscriptions)
        }
    }

    func applicationDidReceiveMemoryWarning(_ application: UIApplication) {
        Task { await HTTP.shared.dropMemory() }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {}
}

/// Talks to the push server (Cloudflare Worker in `worker/`): uploads the device token, the
/// subscriptions and Live Activity push tokens; the server then sends the pushes.
final class RemoteAlertBackend: AlertBackend {
    static let shared = RemoteAlertBackend()

    private let registeredKey = "pushRegisteredAt"
    private let tokenKey = "apnsToken"
    private var lastPayload = ""
    private var lastSent = Date.distantPast

    /// Host from the PUSH_HOST build setting (nil until the server is deployed).
    var host: String? {
        let h = (Bundle.main.object(forInfoDictionaryKey: "PushHost") as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        return h.isEmpty || h.hasPrefix("$(") ? nil : h
    }

    var isConfigured: Bool { host != nil }

    /// True once the server accepted this device in the last week: then it sends the alerts.
    var deliversRemotely: Bool {
        guard isConfigured, let t = UserDefaults.standard.object(forKey: registeredKey) as? Date else { return false }
        return t.timeIntervalSinceNow > -7 * 86_400
    }

    /// "sandbox" for builds installed from Xcode, "production" for TestFlight and the App Store.
    static var environment: String {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .isoLatin1),
              let key = text.range(of: "<key>aps-environment</key>"),
              let open = text.range(of: "<string>", range: key.upperBound..<text.endIndex),
              let close = text.range(of: "</string>", range: open.upperBound..<text.endIndex) else { return "production" }
        return text[open.upperBound..<close.lowerBound] == "development" ? "sandbox" : "production"
    }

    /// Where the push server reads a league from: the ESPN path, "openliga/bl3" or "bbl/bbl"; nil = not covered.
    static func path(for league: League?) -> String? {
        guard let l = league else { return nil }
        switch l.provider {
        case .espn: return l.espn
        case .openliga: return "openliga/\(l.id)"
        case .bbl: return "bbl/bbl"
        case .euroleague: return "euroleague/\(EuroLeague.code(l))"
        default: return nil
        }
    }

    private var deviceToken: String? { UserDefaults.standard.string(forKey: tokenKey) }

    func register(deviceToken: Data) async {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        if hex != self.deviceToken { lastPayload = "" }
        UserDefaults.standard.set(hex, forKey: tokenKey)
    }

    func sync(_ subscriptions: [AlertSubscription]) async {
        guard isConfigured, let token = deviceToken else { return }
        struct Sub: Codable { let kind: String; let leagueId: String; let entityId: String; let name: String; let espn: String; let prefs: AlertPrefs }
        struct Body: Codable { let token: String; let env: String; let subs: [Sub] }
        let subs: [Sub] = subscriptions.compactMap { s in
            guard s.kind == .team || s.kind == .competition || s.kind == .match,
                  let path = Self.path(for: League.byId(s.leagueId)) else { return nil }
            return Sub(kind: s.kind.rawValue, leagueId: s.leagueId, entityId: s.entityId, name: s.name, espn: path, prefs: s.prefs)
        }.sorted { ($0.leagueId, $0.entityId) < ($1.leagueId, $1.entityId) }
        let body = Body(token: token, env: Self.environment, subs: subs)
        // Sorted keys: otherwise the same list can look like a new one.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(body) else { return }
        let signature = String(decoding: data, as: UTF8.self)
        // Only upload on changes, and once every 6 hours to keep the registration fresh.
        guard signature != lastPayload || Date().timeIntervalSince(lastSent) > 6 * 3600 else { return }
        if await post("register", data) {
            lastPayload = signature
            lastSent = Date()
            UserDefaults.standard.set(Date(), forKey: registeredKey)
        }
    }

    func liveActivityStarted(gameId: String, leagueId: String, pushToken: Data?) async {
        guard isConfigured, let pushToken, let path = Self.path(for: League.byId(leagueId)) else { return }
        struct Body: Codable { let gameId: String; let leagueId: String; let espn: String; let pushToken: String; let env: String }
        let hex = pushToken.map { String(format: "%02x", $0) }.joined()
        guard let data = try? JSONEncoder().encode(Body(gameId: gameId, leagueId: leagueId, espn: path, pushToken: hex, env: Self.environment)) else { return }
        for _ in 0..<3 {
            if await post("activity", data) { return }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }

    /// True when the server answered 200.
    func post(_ path: String, _ body: Data) async -> Bool {
        guard let host, let url = URL(string: "https://\(host)/\(path)") else { return false }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = body
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        guard let (_, resp) = try? await URLSession.shared.data(for: req) else { return false }
        return (resp as? HTTPURLResponse)?.statusCode == 200
    }
}
