import Foundation
import SwiftUI
import UserNotifications

/// When the installed app stops opening. An app installed from Xcode with a free developer
/// account is signed for 7 days; its provisioning profile (embedded.mobileprovision in the app)
/// carries the exact expiry. Local reminders are scheduled before it; every launch replaces them,
/// so reinstalling (new expiry) moves the reminders on its own.
enum AppExpiry {
    struct Info {
        let date: Date
        /// True when there was no provisioning profile (simulator, CI build): install date + 7 days.
        let estimated: Bool
    }

    static let remindersKey = "expiryReminders"

    /// TestFlight builds have no provisioning profile; their receipt is named "sandboxReceipt".
    /// (The simulator's is too, so it's excluded.)
    static var isTestFlight: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") == nil
            && Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        #endif
    }
    /// Hours before the expiry that a reminder fires.
    static let reminderHours = [24, 3]
    private static let idPrefix = "app-expiry-"

    // MARK: Reading the expiry

    /// The ExpirationDate inside a provisioning profile (a signed blob that contains a plist).
    static func expiry(inProfile data: Data) -> Date? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else { return nil }
        let plist = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let obj = try? PropertyListSerialization.propertyList(from: plist, options: [], format: nil),
              let dict = obj as? [String: Any] else { return nil }
        return dict["ExpirationDate"] as? Date
    }

    static func current() -> Info? {
        if let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
           let data = try? Data(contentsOf: url), let date = expiry(inProfile: data) {
            return Info(date: date, estimated: false)
        }
        // TestFlight builds last 90 days from their upload, which the app can't know: no date.
        if isTestFlight { return nil }
        // No profile: the app file's creation date is when it was installed (or built).
        if let exe = Bundle.main.executableURL,
           let created = (try? FileManager.default.attributesOfItem(atPath: exe.path))?[.creationDate] as? Date {
            return Info(date: created.addingTimeInterval(7 * 86_400), estimated: true)
        }
        return nil
    }

    // MARK: Reminders

    /// Replaces the pending reminders. Asks for notification permission once if it was never asked.
    static func reschedule() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: reminderHours.map { idPrefix + "\($0)" })
        let enabled = UserDefaults.standard.object(forKey: remindersKey) as? Bool ?? true
        guard enabled, let info = current(), !info.estimated else { return }
        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            status = await center.notificationSettings().authorizationStatus
        }
        guard status == .authorized || status == .provisional else { return }
        for h in reminderHours {
            let fire = info.date.addingTimeInterval(-Double(h) * 3600)
            guard fire > Date().addingTimeInterval(5) else { continue }
            let c = UNMutableNotificationContent()
            c.title = "Scoreline stops opening soon"
            c.body = "Reinstall it from Xcode before \(info.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Fmt.locale))) (\(h == 24 ? "in 24 hours" : "in \(h) hours"))."
            c.sound = .default
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: idPrefix + "\(h)", content: c, trigger: trigger))
        }
    }
}

/// Settings section: when the app expires, a countdown and the reminder switch.
struct AppExpirySection: View {
    @AppStorage(AppExpiry.remindersKey) private var reminders = true
    @ObservedObject private var engine = AlertEngine.shared
    private let info = AppExpiry.current()

    var body: some View {
        Section {
            if let info {
                LabeledContent(info.estimated ? "Expires (estimated)" : "Expires") {
                    Text(info.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Fmt.locale))).foregroundStyle(color(info.date))
                }
                LabeledContent("Time left") {
                    Text(left(info.date)).foregroundStyle(color(info.date))
                }
                if !info.estimated {
                    Toggle("Remind me 24 and 3 hours before", isOn: $reminders).tint(.green)
                        .onChange(of: reminders) { _, _ in Task { await AppExpiry.reschedule() } }
                    if reminders && !engine.authorized {
                        Button("Allow notifications for reminders") {
                            Task { await engine.requestPermission(); await AppExpiry.reschedule() }
                        }
                    }
                }
            } else if AppExpiry.isTestFlight {
                Text("Installed through TestFlight. TestFlight shows how many days are left.")
                    .foregroundStyle(Theme.secondary)
            } else {
                Text("Expiry date not available.").foregroundStyle(Theme.secondary)
            }
        } header: {
            Text("App expiry")
        } footer: {
            Text(AppExpiry.isTestFlight
                 ? "A TestFlight build works for 90 days after it was uploaded. Update it in TestFlight before then."
                 : info?.estimated == true
                 ? "No provisioning profile found (simulator or test build): the date is install time plus 7 days."
                 : "An app installed from Xcode with a free developer account stops opening after 7 days. Reinstall it from Xcode before this time; the reminders then move to the new date.")
        }
    }

    private func left(_ date: Date) -> String {
        let s = date.timeIntervalSinceNow
        if s <= 0 { return "Expired" }
        let d = Int(s) / 86_400, h = Int(s) % 86_400 / 3600, m = Int(s) % 3600 / 60
        if d > 0 { return "\(d) d \(h) h" }
        return h > 0 ? "\(h) h \(m) min" : "\(m) min"
    }

    private func color(_ date: Date) -> Color {
        let s = date.timeIntervalSinceNow
        return s < 86_400 ? .red : s < 2 * 86_400 ? .orange : Theme.secondary
    }
}
