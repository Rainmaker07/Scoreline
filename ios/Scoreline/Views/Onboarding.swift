import SwiftUI
import UserNotifications

/// First start: pick the leagues, the teams and whether to be alerted.
struct OnboardingView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    static let key = "onboarded"

    /// Only for a new install: someone who already chose teams or leagues is not asked.
    static func isDue(_ store: AppStore) -> Bool {
        let d = UserDefaults.standard
        if d.bool(forKey: "shotOnboarding") { return true }
        // The screenshot and check runs start straight into a page.
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-selectedLeague") || arguments.contains("-runDataChecks") { return false }
        if d.bool(forKey: key) { return false }
        if !store.favorites.isEmpty || !store.hiddenLeagues.isEmpty {
            d.set(true, forKey: key)
            return false
        }
        return true
    }

    var body: some View {
        NavigationStack {
            Group {
                if page == 0 {
                    sports
                } else if page == 1 {
                    FavoritesView()
                } else {
                    alerts
                }
            }
            .navigationTitle(page == 0 ? "Your sports" : page == 1 ? "Your teams" : "Alerts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Skip") { finish() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(page < 2 ? "Next" : "Done") {
                        if page < 2 { page += 1 } else { finish() }
                    }
                }
            }
        }
        .interactiveDismissDisabled()
    }

    private var sports: some View {
        List {
            Section {
                ForEach(store.orderedLeagues) { l in
                    let on = !store.hiddenLeagues.contains(l.id)
                    Button {
                        if on { store.hiddenLeagues.insert(l.id) } else { store.hiddenLeagues.remove(l.id) }
                    } label: {
                        HStack(spacing: 12) {
                            LeagueIcon(league: l, size: 26)
                            Text(l.name).foregroundStyle(.white)
                            Spacer()
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(on ? Color.green : Theme.secondary)
                        }
                    }
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            } footer: {
                Text("Leagues you turn off stay out of the menu and Home. Change this later with Edit in the league menu.")
            }
        }
    }

    private var alerts: some View {
        VStack(spacing: 18) {
            Image(systemName: "bell.badge.fill").font(.scaled(size: 52)).foregroundStyle(.yellow)
            Text("Get told when your teams play").font(.title3.weight(.bold)).multilineTextAlignment(.center)
            Text("Kick-off, goals and results for the teams you follow. Set each one with the bell on its page.")
                .font(.subheadline).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            Button("Allow notifications") {
                Task {
                    _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
                    await AlertEngine.shared.refreshAuthorization()
                    finish()
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(.blue)
        }
        .padding(28)
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: Self.key)
        dismiss()
    }
}
