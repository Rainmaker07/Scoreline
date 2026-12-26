import ActivityKit
import SwiftUI

/// Bell button: opens the alert settings for a team / player / rider / competition.
struct AlertBell: View {
    let key: String
    let title: String
    var competition = false
    var favorite: Favorite? = nil
    @EnvironmentObject private var store: AppStore
    @State private var open = false

    var body: some View {
        let on = competition ? store.followedCompetitions.contains(key.replacingOccurrences(of: "league:", with: ""))
                             : (favorite.map { store.stored($0) != nil } ?? false)
        Button { open = true } label: {
            Image(systemName: on ? "bell.fill" : "bell")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(on ? .yellow : .white)
                .frame(width: 32, height: 32)
                .background(.white.opacity(0.18), in: Circle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $open) {
            AlertSettingsSheet(key: key, title: title, competition: competition, favorite: favorite)
                .presentationDetents([.medium, .large])
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
    }
}

struct AlertSettingsSheet: View {
    let key: String
    let title: String
    var competition = false
    var favorite: Favorite? = nil
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var engine = AlertEngine.shared
    @Environment(\.dismiss) private var dismiss

    private var leagueId: String { key.replacingOccurrences(of: "league:", with: "") }
    /// A team followed from another competition keeps its settings under that entry.
    private var prefsKey: String { favorite.flatMap { store.stored($0)?.id } ?? key }

    private var following: Binding<Bool> {
        Binding(
            get: {
                if competition { return store.followedCompetitions.contains(leagueId) }
                guard let f = favorite else { return false }
                return store.stored(f) != nil
            },
            set: { on in
                if competition {
                    if on { store.followedCompetitions.insert(leagueId) } else { store.followedCompetitions.remove(leagueId) }
                } else if let f = favorite {
                    let has = store.stored(f) != nil
                    if on != has { store.toggle(f) }
                }
                if on { Task { await engine.requestPermission() } }
            })
    }

    private func pref(_ kp: WritableKeyPath<AlertPrefs, Bool>) -> Binding<Bool> {
        Binding(
            get: { (store.alertPrefs[prefsKey] ?? (competition ? .competitionDefault : AlertPrefs()))[keyPath: kp] },
            set: { v in
                var p = store.alertPrefs[prefsKey] ?? (competition ? .competitionDefault : AlertPrefs())
                p[keyPath: kp] = v
                store.alertPrefs[prefsKey] = p
            })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(competition ? "Follow \(title)" : "Follow \(title)", isOn: following)
                } footer: {
                    Text(competition ? "Alerts for every game in this competition." : "Also adds \(title) to My Teams.")
                }
                if following.wrappedValue {
                    Section("Notify me about") {
                        Toggle("Starts in 15 minutes", isOn: pref(\.reminder))
                        Toggle("Kick-off / start", isOn: pref(\.start))
                        Toggle("Goals, tries and runs", isOn: pref(\.scores))
                        Toggle("Half-time and period ends", isOn: pref(\.periods))
                        Toggle("Final result", isOn: pref(\.final))
                    }
                    Section {
                        Toggle("Live Activity on the Lock Screen", isOn: pref(\.liveActivity))
                    } footer: {
                        Text("Starts automatically when the game begins.")
                    }
                }
                Section {
                    if !engine.authorized {
                        Button("Allow notifications") { Task { await engine.requestPermission() } }
                    }
                } footer: {
                    Text("Goals, results and Live Activities of most leagues come from the Scoreline server, usually within half a minute, also while the app is closed. If it can’t be reached, scores wait until iOS lets the app check (every 15–60 minutes). Start reminders are always on time.")
                }
            }
            .navigationTitle("Notifications")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await engine.refreshAuthorization() }
        }
    }
}

/// Start / stop a Live Activity for a game from its page.
struct LiveActivityButton: View {
    let game: Game
    @State private var running = false

    var body: some View {
        // Only around the start: iOS ends an activity after some hours.
        let near = game.state == .live || (game.state == .pre && !game.isCalledOff && game.date.timeIntervalSinceNow < 3 * 3600)
        if (near || running) && ActivityAuthorizationInfo().areActivitiesEnabled {
            Button {
                Task { @MainActor in
                    if running {
                        await AlertEngine.shared.stopActivity(gameId: game.id)
                        running = false
                    } else {
                        running = await AlertEngine.shared.startActivity(for: game)
                    }
                }
            } label: {
                Label(running ? "Live Activity on" : "Live Activity", systemImage: running ? "bolt.fill" : "bolt")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(running ? Color.yellow.opacity(0.25) : .white.opacity(0.15), in: Capsule())
                    .foregroundStyle(running ? .yellow : .white)
            }
            .buttonStyle(.plain)
            .task { running = AlertEngine.shared.activity(for: game.id) != nil }
        } else {
            // Still looks for a running activity (one started earlier).
            Color.clear.frame(height: 0).task { running = AlertEngine.shared.activity(for: game.id) != nil }
        }
    }
}

/// Icon of a followed team / rider / player in a fixed 28 pt slot, so names and dividers line up
/// (the wide "person.3" symbol used to stick out past the row's edge).
private struct FollowIcon: View {
    let favorite: Favorite

    var body: some View {
        Group {
            if favorite.kind == .team, favorite.logo != nil {
                LogoView(url: favorite.logo, fallback: favorite.abbr, size: 28)
            } else {
                Image(systemName: favorite.kind == .team ? "shield" : favorite.kind == .rider ? "bicycle" : "tennis.racket")
            }
        }
        .frame(width: 28, height: 28)
    }
}

/// Settings section listing everything that sends alerts.
struct NotificationSettingsSection: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var engine = AlertEngine.shared

    var body: some View {
        Section {
            Toggle("Alert notifications", isOn: $store.alertsEnabled)
                .onChange(of: store.alertsEnabled) { _, _ in Task { await engine.masterSwitchesChanged() } }
            Toggle("Live Activities", isOn: $store.liveActivitiesEnabled)
                .onChange(of: store.liveActivitiesEnabled) { _, _ in Task { await engine.masterSwitchesChanged() } }
            HStack {
                Text("iOS permission")
                Spacer()
                Text(engine.authorized ? "Allowed" : "Off").foregroundStyle(Theme.secondary)
            }
            if !engine.authorized {
                Button("Allow notifications") { Task { await engine.requestPermission() } }
            }
            ForEach(store.favorites) { f in
                NavigationLink {
                    AlertSettingsSheet(key: f.id, title: f.name, favorite: f)
                } label: {
                    HStack(spacing: 12) {
                        FollowIcon(favorite: f)
                        Text(f.name)
                    }
                }
            }
            ForEach(Array(store.followedCompetitions).sorted(), id: \.self) { id in
                if let l = League.byId(id) {
                    NavigationLink {
                        AlertSettingsSheet(key: "league:\(id)", title: l.name, competition: true)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "trophy").frame(width: 28, height: 28)
                            Text(l.name)
                        }
                    }
                }
            }
        } header: {
            Text("Alerts & Live Activities")
        } footer: {
            Text("The two switches turn all alerts or all automatic Live Activities off without losing your team settings. Follow teams with the star or bell on their page, and competitions with the bell on the league page.")
        }
    }
}
