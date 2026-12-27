import SwiftUI

struct RootView: View {
    @ObservedObject private var store = AppStore.shared
    @AppStorage("selectedLeague") private var selected = "home"
    @AppStorage("leagueSwitcher") private var switcher = "menu"
    @State private var openGame: Game?
    @State private var refresh = 0
    @State private var menuOpen = false
    @State private var path = NavigationPath()
    @State private var sheet: MenuSheet?
    @State private var showCrashBanner = false
    @State private var mainTab = 0
    @State private var onboarding = false
    @State private var shotAlerts: ShotAlerts?

    private var league: League? { League.byId(selected) }

    /// scoreline://game/<league>/<game id> from a Live Activity or a notification.
    private func openLink(_ url: URL) {
        let parts = url.pathComponents.filter { $0 != "/" }
        guard url.host == "game", parts.count == 2, League.byId(parts[0]) != nil else { return }
        CrashLog.crumb("Open link \(url.absoluteString)")
        let game = stubGame(id: parts[1], leagueId: parts[0], date: Date())
        // Whatever is in front (settings, an article, another match) closes first, then the match shows.
        let root = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first { $0.isKeyWindow }?.rootViewController
        if root?.presentedViewController != nil {
            sheet = nil
            openGame = nil
            root?.dismiss(animated: true)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 600_000_000)
                mainTab = 0
                openGame = game
            }
        } else {
            mainTab = 0
            openGame = game
        }
    }

    var body: some View {
        TabView(selection: $mainTab) {
            scoresTab
                .tabItem { Label("Scores", systemImage: "sportscourt.fill") }
                .tag(0)
            NewsTab()
                .tabItem { Label("News", systemImage: "newspaper.fill") }
                .tag(1)
        }
        .environment(\.pageColor, league?.color ?? "1c2a4a")
        // Live Activity tap: scoreline://game/<league>/<game id>
        .onOpenURL { url in openLink(url) }
        // Notification taps (also when the app was closed) arrive through DeepLink.
        .onReceive(DeepLink.shared.$url) { url in
            guard let url else { return }
            DeepLink.shared.url = nil
            openLink(url)
        }
        .onChange(of: selected) { _, id in CrashLog.crumb("League menu → \(id)") }
        .onChange(of: openGame?.id) { _, id in if let id, let g = openGame { CrashLog.crumb("Game sheet \(g.leagueId)/\(id)") } }
        .onChange(of: menuOpen) { _, open in CrashLog.crumb(open ? "League menu opened" : "League menu closed") }
        .alert("Scoreline crashed last time", isPresented: $showCrashBanner) {
            Button("View report") { sheet = .settings; CrashLog.markSeen() }
            Button("Later", role: .cancel) { CrashLog.markSeen() }
        } message: {
            Text("A crash report was saved. You can copy or share it from Settings → Crash Log.")
        }
        .task {
            if CrashLog.hasUnseen { showCrashBanner = true }
            onboarding = OnboardingView.isDue(store)
            await AppExpiry.reschedule()
            Task.detached(priority: .background) { HTTP.shared.prune() }
            CrashLog.crumb("Launch, league \(selected)")
            // Launch options used by the GitHub build (see ScreenshotMode).
            let d = UserDefaults.standard
            if d.bool(forKey: "runDataChecks") { await DataChecks.runForCI(); return }
            if d.bool(forKey: "shotMenu") { menuOpen = true }
            if d.bool(forKey: "shotSettings") { sheet = .settings }
            if d.string(forKey: "shotSearch") != nil { sheet = .search }
            if let what = d.string(forKey: "shotAlerts") { shotAlerts = ShotAlerts.make(what, store: store) }
            if let spec = d.string(forKey: "shotRoute"), let route = await ScreenshotMode.route(spec) { path.append(route) }
        }
        .gameSheet($openGame)
        // The page of a league just removed isn't loaded any more.
        .onChange(of: store.hiddenLeagues) { _, removed in if removed.contains(selected) { selected = "home" } }
        .sheet(item: $shotAlerts) { s in
            AlertSettingsSheet(key: s.id, title: s.title, competition: s.competition, favorite: s.favorite)
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $onboarding) {
            OnboardingView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .sheet(item: $sheet) { s in
            Group {
                switch s {
                case .search:
                    SearchView { route in
                        sheet = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { path.append(route) }
                    }
                case .edit:
                    EditLeaguesView()
                case .settings:
                    SettingsView()
                }
            }
            .environmentObject(store)
            .preferredColorScheme(.dark)
        }
        .environmentObject(store)
        // Dates SwiftUI writes itself ("3 min ago") in the app's language too.
        .environment(\.locale, Fmt.locale)
        .preferredColorScheme(.dark)
        .tint(.white)
    }

    @ViewBuilder private var scoresTab: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .topTrailing) {
                ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        topBar
                        if switcher == "bar" { LeagueStrip(selected: $selected) }
                        OfflineBanner()
                        content
                        UpdatedLine()
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 40)
                }
                .environment(\.scrollPageTo, { id in withAnimation(.snappy) { proxy.scrollTo(id, anchor: UnitPoint(x: 0, y: 0.15)) } })
                .scrollIndicators(.hidden)
                .refreshable { await Refreshing.run { refresh += 1 } }
                .environment(\.refreshTick, refresh)
                // Behind the News tab or a match sheet the page stops polling.
                .environment(\.pollingPaused, mainTab != 0 || openGame != nil)
                .background(PageBackground(color: league?.color ?? "1c2a4a"))
                }

                if menuOpen {
                    Color.black.opacity(0.35)
                        .ignoresSafeArea()
                        .onTapGesture { withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) { menuOpen = false } }
                    LeagueMenu(selected: selected,
                               onSelect: { id in
                                   withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) { menuOpen = false }
                                   selected = id
                               },
                               onSheet: { s in
                                   withAnimation { menuOpen = false }
                                   sheet = s
                               },
                               onMyTeams: {
                                   withAnimation { menuOpen = false }
                                   path.append(Route.favorites)
                               })
                        .padding(.top, 4)
                        .padding(.trailing, 12)
                        .transition(.scale(scale: 0.6, anchor: .topTrailing).combined(with: .opacity))
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { RouteView(route: $0) }
        }
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 10) {
            if let league {
                // League pages: the league is the title; the switcher shows just its icon.
                LeagueIcon(league: league, size: 32)
                Text(league.name)
                    .font(.scaled(size: 28, weight: .heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
            } else {
                Text("Scoreline")
                    .font(.scaled(size: 34, weight: .heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Spacer(minLength: 8)
            if let league, league.isTeamSport || league.id == "f1" || league.id == "cycling" {
                AlertBell(key: "league:\(league.id)", title: league.name, competition: true)
            }
            if switcher == "bar" { moreButton } else { switchButton }
        }
        .padding(.top, 8)
    }

    private var switchButton: some View {
        Button {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) { menuOpen.toggle() }
        } label: {
            HStack(spacing: 6) {
                if let league {
                    LeagueIcon(league: league, size: 22)
                } else {
                    Image(systemName: "house.fill")
                }
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .rotationEffect(.degrees(menuOpen ? 180 : 0))
            }
            .font(.headline)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(league.map { "Switch league, current: \($0.name)" } ?? "Switch league")
    }

    /// With the icon bar: what else the menu holds.
    private var moreButton: some View {
        Menu {
            Button { sheet = .search } label: { Label("Search", systemImage: "magnifyingglass") }
            Button { path.append(Route.favorites) } label: { Label("My Teams", systemImage: "star") }
            Button { sheet = .edit } label: { Label("Edit Leagues", systemImage: "slider.horizontal.3") }
            Button { sheet = .settings } label: { Label("Settings", systemImage: "gearshape") }
        } label: {
            Image(systemName: "ellipsis")
                .font(.headline)
                .frame(width: 40, height: 40)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 1))
        }
        .accessibilityLabel("Search, leagues and settings")
    }

    @ViewBuilder private var content: some View {
        if let league {
            switch league.family {
            case .tennis:
                TennisView(refresh: refresh)
            case .cycling:
                CyclingView(refresh: refresh)
            case .motorsport:
                F1View(refresh: refresh)
            default:
                LeaguePage(league: league, refresh: refresh, openGame: $openGame)
                    .id(league.id)
            }
        } else {
            HomeView(refresh: refresh, openGame: $openGame) { selected = $0 }
        }
    }
}

/// A match in a sheet, the same from every page.
private struct GameSheet: View {
    let game: Game

    var body: some View {
        NavigationStack {
            GameDetailView(game: game)
                .navigationDestination(for: Route.self) { RouteView(route: $0) }
        }
        .presentationDragIndicator(.visible)
        .presentationBackground { PageBackground(color: game.league.color) }
        .environment(\.pageColor, game.league.color)
        .environmentObject(AppStore.shared)
    }
}

extension View {
    func gameSheet(_ game: Binding<Game?>) -> some View { sheet(item: game) { GameSheet(game: $0) } }
}

/// League-coloured backdrop over the whole page, darkening towards the bottom (Apple Sports
/// style; cards on top are a see-through darker shade of it). Without a colour it uses the
/// current page colour from the environment.
struct PageBackground: View {
    var color: String? = nil
    @Environment(\.pageColor) private var envColor
    var body: some View {
        let c = color ?? envColor
        LinearGradient(colors: [Color(hex: c), Color.deep(c, 0.55), Color.deep(c, 0.3)],
                       startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.35), value: c)
    }
}

struct LeagueIcon: View {
    let league: League
    var size: CGFloat = 24
    var body: some View {
        if let logo = league.logo, ["atp", "cycling", "prem"].contains(league.id) {
            // Dark logos: show them on a light badge so they're visible on the dark UI.
            LogoView(url: logo, fallback: league.short, size: size * 0.8)
                .frame(width: size, height: size)
                .background(Color.white, in: RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        } else if let logo = league.logo {
            LogoView(url: logo, fallback: league.short, size: size)
        } else {
            Image(systemName: league.glyph ?? "sportscourt")
                .font(.scaled(size: size * 0.8))
                .frame(width: size, height: size)
        }
    }
}

enum MenuSheet: String, Identifiable {
    case search, edit, settings
    var id: String { rawValue }
}

/// Floating league switcher.
struct LeagueMenu: View {
    let selected: String
    let onSelect: (String) -> Void
    let onSheet: (MenuSheet) -> Void
    let onMyTeams: () -> Void
    @EnvironmentObject private var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Button { onSheet(.settings) } label: { Image(systemName: "gearshape").font(.body) }
                    .buttonStyle(.plain)
                    .padding(.trailing, 14)
                Button("Edit") { onSheet(.edit) }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.plain)
            }
            .foregroundStyle(Color(hex: "8ab4ff"))
            .font(.subheadline)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 4)
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    item(icon: AnyView(Image(systemName: "magnifyingglass").font(.body)), title: "Search", subtitle: nil, on: false) { onSheet(.search) }
                    item(icon: AnyView(Image(systemName: "house.fill").font(.body)), title: "Home", subtitle: nil, on: selected == "home") { onSelect("home") }
                    item(icon: AnyView(Image(systemName: "star.fill").font(.body)), title: "My Teams", subtitle: nil, on: false) { onMyTeams() }
                    ForEach(sportGroups) { g in
                        if g.leagues.count == 1, let l = g.leagues.first {
                            item(icon: AnyView(LeagueIcon(league: l, size: 22)), title: l.name, subtitle: l, on: selected == l.id) { onSelect(l.id) }
                                .id(l.id)
                        } else {
                            sportHeader(g)
                            if isExpanded(g) {
                                ForEach(g.leagues) { l in
                                    item(icon: AnyView(LeagueIcon(league: l, size: 20)), title: l.name, subtitle: l, on: selected == l.id) { onSelect(l.id) }
                                        .padding(.leading, 18)
                                        .id(l.id)
                                        .transition(.opacity.combined(with: .move(edge: .top)))
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 10)
            }
            .frame(maxHeight: UIScreen.main.bounds.height * 0.6)
            .onAppear {
                // Open on the current league: its sport group expanded, the row in the middle.
                guard selected != "home", let l = League.byId(selected) else { return }
                let f = l.isNationalTeams ? "national" : l.family.rawValue
                var closed = Set(collapsedRaw.split(separator: ",").map(String.init))
                if closed.remove(f) != nil { collapsedRaw = closed.sorted().joined(separator: ",") }
                DispatchQueue.main.async { proxy.scrollTo(selected, anchor: .center) }
            }
            }
        }
        .frame(width: 250)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(.white.opacity(0.15), lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 30, y: 10)
    }

    @AppStorage("expandedSports") private var expandedRaw = ""
    @AppStorage("collapsedSports") private var collapsedRaw = ""

    struct SportGroup: Identifiable {
        let family: Family
        let leagues: [League]
        var national = false
        var id: String { national ? "national" : family.rawValue }
        var title: String { national ? "National Teams" : family.title }
        var symbol: String { national ? "flag.fill" : family.symbol }
    }

    private var sportGroups: [SportGroup] {
        // Clubs by sport; national-team competitions in their own group.
        var order: [String] = []
        var map: [String: [League]] = [:]
        for l in store.visibleLeagues {
            let key = l.isNationalTeams ? "national" : l.family.rawValue
            if map[key] == nil { order.append(key) }
            map[key, default: []].append(l)
        }
        return order.map { key in
            let ls = map[key] ?? []
            return SportGroup(family: ls.first?.family ?? .soccer, leagues: ls, national: key == "national")
        }
    }

    /// Open if the user opened it, or if it holds the selected league and the user hasn't closed it.
    private func isExpanded(_ g: SportGroup) -> Bool {
        let f = Substring(g.id)
        if expandedRaw.split(separator: ",").contains(f) { return true }
        return g.leagues.contains { $0.id == selected } && !collapsedRaw.split(separator: ",").contains(f)
    }

    private func sportHeader(_ g: SportGroup) -> some View {
        let open = isExpanded(g)
        return Button {
            withAnimation(.snappy) {
                var set = Set(expandedRaw.split(separator: ",").map(String.init))
                var closed = Set(collapsedRaw.split(separator: ",").map(String.init))
                if open {
                    set.remove(g.id); closed.insert(g.id)
                } else {
                    set.insert(g.id); closed.remove(g.id)
                }
                expandedRaw = set.sorted().joined(separator: ",")
                collapsedRaw = closed.sorted().joined(separator: ",")
            }
        } label: {
            HStack(spacing: 11) {
                Image(systemName: g.symbol).font(.body).frame(width: 24)
                VStack(alignment: .leading, spacing: 0) {
                    Text(g.title).font(.body.weight(.semibold))
                    if !open {
                        Text(g.leagues.map(\.short).joined(separator: " · "))
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.secondary)
                    .rotationEffect(.degrees(open ? 90 : 0))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func item(icon: AnyView, title: String, subtitle: League?, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                icon.frame(width: 24)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.body.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                    if let subtitle { LeagueStatusText(league: subtitle) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(on ? Color.white.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// "Off Season", "2 live", "Next: Sat 29 Nov" … under each league in the menu.
struct LeagueStatusText: View {
    let league: League
    @State private var text: String?

    var body: some View {
        // Always render (even empty): an empty view never runs its .task.
        Text(text ?? " ")
            .font(.caption.weight(.semibold))
            .foregroundStyle((text ?? "").hasSuffix("live") ? Theme.live : Theme.secondary)
            .lineLimit(1)
            .task(id: league.id) { text = await Self.status(league) }
    }

    static func status(_ league: League) async -> String? {
        await league.status()
    }
}

/// Following (shown leagues, in your order) and More to Follow (hidden leagues).
/// Tap the star to follow or unfollow; alerts for unfollowed leagues pause.
struct EditLeaguesView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    private var following: [League] { store.orderedLeagues.filter { !store.hiddenLeagues.contains($0.id) } }
    private var more: [League] { store.orderedLeagues.filter { store.hiddenLeagues.contains($0.id) } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(following) { l in
                        row(l, followed: true)
                    }
                    .onMove { from, to in
                        // Reorder within Following, keeping hidden leagues where they are.
                        var ids = following.map(\.id)
                        ids.move(fromOffsets: from, toOffset: to)
                        store.leagueOrder = ids + more.map(\.id)
                        UserDefaults.standard.set(true, forKey: "leagueOrderMoved")
                    }
                } header: {
                    Text("Following")
                } footer: {
                    Text("Drag to reorder. These leagues are in the switcher and on Home. The icon bar keeps sports together.")
                }
                if !more.isEmpty {
                    Section {
                        ForEach(more) { l in row(l, followed: false) }
                    } header: {
                        Text("More to Follow")
                    } footer: {
                        Text("Alerts for these leagues are paused; your alert settings are kept.")
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Leagues")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func row(_ l: League, followed: Bool) -> some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(.snappy) { toggle(l, follow: !followed) }
            } label: {
                Image(systemName: followed ? "star.fill" : "star")
                    .font(.scaled(size: 15, weight: .semibold))
                    .foregroundStyle(followed ? .black : .white)
                    .frame(width: 30, height: 30)
                    .background(followed ? Color.white : Color.white.opacity(0.15), in: Circle())
            }
            .buttonStyle(.borderless)
            LeagueIcon(league: l, size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(l.name).foregroundStyle(followed ? .white : Theme.secondary)
                if let next = l.nextEdition() {
                    Text("Back \(Fmt.dateYear(next))").font(.caption2).foregroundStyle(Theme.secondary)
                }
            }
            Spacer()
        }
        .opacity(followed ? 1 : 0.75)
        .moveDisabled(!followed)
    }

    private func toggle(_ l: League, follow: Bool) {
        if follow {
            store.hiddenLeagues.remove(l.id)
            // Back at the end of the Following list.
            let shown = store.leagueOrder.filter { !store.hiddenLeagues.contains($0) && $0 != l.id }
            let hidden = store.leagueOrder.filter { store.hiddenLeagues.contains($0) }
            store.leagueOrder = shown + [l.id] + hidden
        } else {
            store.hiddenLeagues.insert(l.id)
        }
        Task { await AlertEngine.shared.refresh() }
    }
}

/// Alternate app icons (Settings → App Icon).
struct AppIconPicker: View {
    @State private var current = UIApplication.shared.alternateIconName
    private let icons: [(name: String?, title: String, preview: String)] = [
        (nil, "Classic", "AppIcon"), ("AppIcon-Light", "Light", "AppIcon-Light"),
        ("AppIcon-Glass", "Glass", "AppIcon-Glass"), ("AppIcon-Stadium", "Stadium Lights", "AppIcon-Stadium"),
    ]

    var body: some View {
        Section("App Icon") {
            ForEach(icons, id: \.title) { icon in
                Button {
                    guard UIApplication.shared.supportsAlternateIcons else { return }
                    UIApplication.shared.setAlternateIconName(icon.name) { _ in
                        DispatchQueue.main.async { current = UIApplication.shared.alternateIconName }
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(uiImage: UIImage(named: icon.preview + "-preview") ?? UIImage())
                            .resizable().frame(width: 40, height: 40)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        Text(icon.title).foregroundStyle(.white)
                        Spacer()
                        if current == icon.name { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                    }
                }
            }
        }
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var customPhotos = CustomPhotos.shared
    @State private var cleared = false
    @AppStorage("spanishSurnames") private var spanishSurnames = true
    @AppStorage("compactRows") private var compactRows = false
    @AppStorage("hideSeasonal") private var hideSeasonal = true
    @AppStorage("whatIfEnabled") private var whatIfEnabled = false
    @AppStorage("leagueSwitcher") private var switcher = "menu"
    @AppStorage(Spoilers.key) private var hideScores = false

    var body: some View {
        NavigationStack {
            List {
                NotificationSettingsSection()
                Section {
                    Picker("League switcher", selection: $switcher) {
                        Text("Menu").tag("menu")
                        Text("Icon bar").tag("bar")
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("League switcher")
                } footer: {
                    Text("Menu: the button at the top right. Icon bar: every league in a row, grouped by sport and country.")
                }
                Section {
                    Toggle("Hide scores until tapped", isOn: $hideScores).tint(.green)
                        .onChange(of: hideScores) { _, _ in Task { await AlertEngine.shared.refresh() } }
                    Toggle("Compact match list", isOn: $compactRows).tint(.green)
                    Toggle("Hide tournaments between editions", isOn: $hideSeasonal).tint(.green)
                    Toggle("“What if” calculator", isOn: $whatIfEnabled).tint(.green)
                } header: {
                    Text("Scores")
                } footer: {
                    Text("Hiding scores also takes them out of notifications and stops Live Activities; widgets and the watch still show them. Compact shows about twice as many matches. World Cup, EURO and the other tournaments come back 45 days before they start. “What if” adds a wand to football league tables: pick results and see the table they would give.")
                }
                Section {
                    Toggle("Keep Spanish double surnames", isOn: $spanishSurnames).tint(.green)
                } header: {
                    Text("Player names")
                } footer: {
                    Text("Match events show an initial and the surname. With this on, names with two common Spanish surnames keep both (\"P. González López\"). Off: surname only (\"P. López\").")
                }
                AppIconPicker()
                APIFootballSettings()
                AppExpirySection()
                Section {
                    NavigationLink {
                        CustomPhotosList()
                    } label: {
                        LabeledContent("Custom photos", value: customPhotos.entries.isEmpty ? "None" : "\(customPhotos.entries.count)")
                    }
                } footer: {
                    Text("Your own photos for tennis players, riders and cycling teams, stored on this iPhone.")
                }
                Section("Diagnostics") {
                    NavigationLink {
                        CrashLogView()
                    } label: {
                        let crashes = CrashLog.entries().count
                        LabeledContent("Crash Log", value: crashes == 0 ? "No crashes" : String(crashes))
                    }
                }
                Section("Data") {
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
                    NavigationLink("Check data sources") { DataChecksView() }
                }
                Section("Sources") {
                    Text("Scores, standings and stats: ESPN")
                    Text("Advanced football stats: API-Football (your key)")
                    Text("3. Liga: OpenLigaDB · Formula 1: Jolpica")
                    Text("easyCredit BBL: easycredit-bbl.de")
                    Text("Grand Tours and logos: Wikipedia (CC BY-SA)")
                }
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
                Section("About") {
                    LabeledContent("Version", value: AppVersion.display)
                }
            }
            // The league menu and Home follow the switch at once.
            .onChange(of: hideSeasonal) { _, _ in AppStore.shared.objectWillChange.send() }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// API-Football key and today's remaining requests.
struct APIFootballSettings: View {
    @State private var key = UserDefaults.standard.string(forKey: "apiFootballKey") ?? ""
    @State private var quota: String?

    var body: some View {
        Section {
            SecureField("API key", text: $key)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit { save() }
            if APIFootball.hasKey {
                LabeledContent("Today", value: quota ?? "…")
            }
        } header: {
            Text("API-Football")
        } footer: {
            Text("xG, player ratings, momentum and head-to-head for football. Free key at dashboard.api-football.com (100 requests a day). Without a key these cards are hidden. A key in Local.xcconfig works too.")
        }
        .task(id: key) {
            try? await Task.sleep(nanoseconds: 600_000_000)
            save()
            quota = APIFootball.hasKey ? await APIFootball.quota() : nil
        }
    }

    private func save() { APIFootball.setKey(key) }
}

struct SearchView: View {
    let open: (Route) -> Void
    @State private var query = UserDefaults.standard.string(forKey: "shotSearch") ?? ""
    @State private var hits: [ESPN.SearchHit] = []
    @State private var local: [SearchIndex.Hit] = []
    @State private var searching = false
    @Environment(\.dismiss) private var dismiss

    private func row(name: String, subtitle: String, image: URL?, isTeam: Bool) -> some View {
        HStack(spacing: 12) {
            if isTeam {
                LogoView(url: image, fallback: name, size: 30)
            } else {
                CachedImage(url: image) { $0.resizable().scaledToFill() } placeholder: { Theme.card2 }
                    .frame(width: 30, height: 30).clipShape(Circle())
            }
            VStack(alignment: .leading) {
                Text(name).font(.body.weight(.semibold))
                Text(subtitle).font(.caption).foregroundStyle(Theme.secondary)
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(hits) { h in
                    Button {
                        open(h.kind == "team" ? .team(leagueId: h.leagueId, teamId: h.entityId)
                                              : .player(leagueId: h.leagueId, playerId: h.entityId))
                    } label: {
                        row(name: h.name, subtitle: h.subtitle, image: h.image, isTeam: h.kind == "team")
                    }
                }
                ForEach(local.filter { l in !hits.contains { $0.name.caseInsensitiveCompare(l.name) == .orderedSame } }) { h in
                    Button { open(h.route) } label: {
                        row(name: h.name, subtitle: h.subtitle, image: h.image, isTeam: h.isTeam)
                    }
                }
                if hits.isEmpty && local.isEmpty && !query.isEmpty && !searching {
                    Text("No teams or players found.").foregroundStyle(Theme.secondary)
                }
            }
            .overlay { if searching { ProgressView() } }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Teams and players")
            .task(id: query) {
                let q = query.trimmingCharacters(in: .whitespaces)
                guard q.count >= 2 else { hits = []; local = []; searching = false; return }
                try? await Task.sleep(nanoseconds: 350_000_000)
                if Task.isCancelled { return }
                searching = true
                async let own = SearchIndex.search(q)
                let results = await ESPN.search(q)
                // A newer search is running: it shows its own results.
                if Task.isCancelled { return }
                hits = results
                let found = await own
                if Task.isCancelled { return }
                local = found
                searching = false
            }
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
}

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
