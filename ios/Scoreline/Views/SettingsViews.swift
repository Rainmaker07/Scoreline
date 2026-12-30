import SwiftUI

/// The Settings tab: six topics, each on its own page.
struct SettingsTab: View {
    enum Topic: String, CaseIterable, Hashable {
        case appearance, scores, alerts, content, data, about

        var title: String {
            switch self {
            case .appearance: return "Appearance"
            case .scores: return "Scores & matches"
            case .alerts: return "Alerts"
            case .content: return "My content"
            case .data: return "Data"
            case .about: return "About"
            }
        }
        var symbol: String {
            switch self {
            case .appearance: return "paintbrush.fill"
            case .scores: return "sportscourt.fill"
            case .alerts: return "bell.fill"
            case .content: return "star.fill"
            case .data: return "key.fill"
            case .about: return "info"
            }
        }
        var color: Color {
            switch self {
            case .appearance: return Color(hex: "0a84ff")
            case .scores: return Color(hex: "8e5bd9")
            case .alerts: return Color(hex: "ff453a")
            case .content: return Color(hex: "ff9f0a")
            case .data: return Color(hex: "1f8a9a")
            case .about: return Color(hex: "636b78")
            }
        }
    }

    @EnvironmentObject private var store: AppStore
    @AppStorage("leagueSwitcher") private var switcher = "menu"
    @AppStorage("compactRows") private var compactRows = false
    @AppStorage("whatIfEnabled") private var whatIfEnabled = false
    @AppStorage(Spoilers.key) private var hideScores = false
    /// `-shotSettings appearance` opens that page (screenshots of the build).
    @State private var path: [Topic] = UserDefaults.standard.string(forKey: "shotSettings").flatMap(Topic.init).map { [$0] } ?? []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(Topic.allCases, id: \.self) { topic in
                        NavigationLink(value: topic) { card(topic) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Settings")
            .navigationDestination(for: Topic.self) { page($0) }
        }
    }

    private func card(_ topic: Topic) -> some View {
        HStack(spacing: 14) {
            Image(systemName: topic.symbol)
                .font(.body.weight(.bold))
                .frame(width: 34, height: 34)
                .background(topic.color, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(topic.title).font(.headline)
                Text(summary(topic)).font(.footnote).foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.tertiary)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(Rectangle())
    }

    /// What is inside and how it is set.
    private func summary(_ topic: Topic) -> String {
        switch topic {
        case .appearance:
            return "\(switcher == "bar" ? "Icon bar" : "Menu") · \(compactRows ? "compact" : "full") match list · app icon"
        case .scores:
            return "Scores \(hideScores ? "hidden" : "shown") · “What if” \(whatIfEnabled ? "on" : "off")"
        case .alerts:
            let on = [store.alertsEnabled ? "Notifications" : nil, store.liveActivitiesEnabled ? "Live Activities" : nil].compactMap { $0 }
            return on.isEmpty ? "Everything off" : on.joined(separator: " and ") + " on"
        case .content:
            return "\(store.visibleLeagues.count) leagues · news · custom photos"
        case .data:
            return "API key \(APIFootball.hasKey ? "set" : "not set") · data check · cache"
        case .about:
            return "Version \(AppVersion.display) · crash log · credits"
        }
    }

    @ViewBuilder private func page(_ topic: Topic) -> some View {
        Group {
            switch topic {
            case .appearance: AppearanceSettings()
            case .scores: ScoreSettings()
            case .alerts: List { NotificationSettingsSection() }
            case .content: ContentSettings()
            case .data: DataSettings()
            case .about: AboutSettings()
            }
        }
        .navigationTitle(topic.title)
    }
}

private struct AppearanceSettings: View {
    @AppStorage("leagueSwitcher") private var switcher = "menu"
    @AppStorage("compactRows") private var compactRows = false

    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    choice("menu", "Menu")
                    choice("bar", "Icon bar")
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } header: {
                Text("League switcher")
            }
            Section {
                Toggle("Compact match list", isOn: $compactRows).tint(.green)
            } header: {
                Text("Match lists")
            } footer: {
                Text("About twice as many matches on a screen.")
            }
            AppIconPicker()
        }
    }

    /// A small drawing of each switcher.
    private func choice(_ value: String, _ title: String) -> some View {
        Button { switcher = value } label: {
            VStack(spacing: 8) {
                VStack(alignment: .trailing, spacing: 6) {
                    if value == "menu" {
                        Capsule().fill(.white.opacity(0.3)).frame(width: 36, height: 14)
                        RoundedRectangle(cornerRadius: 7).fill(.white.opacity(0.2)).frame(width: 64, height: 50)
                    } else {
                        HStack(spacing: 5) {
                            ForEach(0..<5, id: \.self) { _ in Circle().fill(.white.opacity(0.3)).frame(width: 18, height: 18) }
                        }
                        RoundedRectangle(cornerRadius: 7).fill(.white.opacity(0.12)).frame(height: 42)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 76, alignment: .topTrailing)
                Text(title).font(.subheadline.weight(.bold))
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color(hex: "0a84ff"), lineWidth: switcher == value ? 2 : 0))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(switcher == value ? .isSelected : [])
    }
}

private struct ScoreSettings: View {
    @AppStorage("spanishSurnames") private var spanishSurnames = true
    @AppStorage("hideSeasonal") private var hideSeasonal = true
    @AppStorage("whatIfEnabled") private var whatIfEnabled = false
    @AppStorage(Spoilers.key) private var hideScores = false

    var body: some View {
        List {
            Section {
                Toggle("Hide scores until tapped", isOn: $hideScores).tint(.green)
                    .onChange(of: hideScores) { _, _ in Task { await AlertEngine.shared.refresh() } }
            } footer: {
                Text("Also takes scores out of notifications and stops Live Activities. Widgets and the watch still show them.")
            }
            Section {
                Toggle("“What if” calculator", isOn: $whatIfEnabled).tint(.green)
            } footer: {
                Text("A wand beside football league tables: pick results and see the table they would give.")
            }
            Section {
                Toggle("Hide tournaments between editions", isOn: $hideSeasonal).tint(.green)
            } footer: {
                Text("World Cup, EURO and the other tournaments come back 45 days before they start.")
            }
            Section {
                Toggle("Keep Spanish double surnames", isOn: $spanishSurnames).tint(.green)
            } footer: {
                Text("Match events: \"P. González López\". Off: \"P. López\".")
            }
        }
        // The league switcher and Home follow the switch at once.
        .onChange(of: hideSeasonal) { _, _ in AppStore.shared.objectWillChange.send() }
    }
}

private struct ContentSettings: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var customPhotos = CustomPhotos.shared
    @State private var editing = false
    @State private var newsSources = false

    var body: some View {
        List {
            Section {
                Button { editing = true } label: {
                    LabeledContent("Edit leagues", value: "\(store.visibleLeagues.count)")
                }
                Button("News sources") { newsSources = true }
                NavigationLink {
                    CustomPhotosList()
                } label: {
                    LabeledContent("Custom photos", value: customPhotos.entries.isEmpty ? "None" : "\(customPhotos.entries.count)")
                }
            } footer: {
                Text("Custom photos are your own pictures for tennis players, riders and cycling teams.")
            }
        }
        .sheet(isPresented: $editing) { EditLeaguesView().environmentObject(store) }
        .sheet(isPresented: $newsSources) { NewsSourcesView().environmentObject(store) }
    }
}

private struct DataSettings: View {
    @State private var cleared = false

    var body: some View {
        List {
            APIFootballSettings()
            Section {
                NavigationLink("Check data sources") { DataChecksView() }
                Button(cleared ? "Cache cleared" : "Clear cached data") {
                    Task {
                        await HTTP.shared.clearAll()
                        ImageStore.shared.clear()
                        LoaderMemory.clear()
                        WikiLogo.forgetSaved()
                        URLCache.shared.removeAllCachedResponses()
                        cleared = true
                    }
                }
                .disabled(cleared)
            }
        }
    }
}

private struct AboutSettings: View {
    var body: some View {
        List {
            Section {
                LabeledContent("Version", value: AppVersion.display)
                NavigationLink {
                    CrashLogView()
                } label: {
                    let crashes = CrashLog.entries().count
                    LabeledContent("Crash Log", value: crashes == 0 ? "No crashes" : String(crashes))
                }
            }
            AppExpirySection()
            Section("Sources") {
                Text("Scores, standings and stats: ESPN")
                Text("Advanced football stats and BCL scores: API-Sports (your key)")
                Text("3. Liga: OpenLigaDB · Formula 1: Jolpica")
                Text("easyCredit BBL: easycredit-bbl.de")
                Text("Grand Tours and logos: Wikipedia (CC BY-SA)")
            }
            .font(.footnote)
            .foregroundStyle(Theme.secondary)
        }
    }
}
