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
    /// How far a league page is being swiped, and where a new one slides in from.
    @State private var swipe: CGFloat = 0
    @State private var slideIn: CGFloat = 0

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
            SettingsTab()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag(2)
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
            Button("View report") { mainTab = 2; CrashLog.markSeen() }
            Button("Later", role: .cancel) { CrashLog.markSeen() }
        } message: {
            Text("A crash report was saved. You can copy or share it from Settings → About → Crash Log.")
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
            if d.string(forKey: "shotSettings") != nil { mainTab = 2 }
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
                        swipeableContent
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

    /// The leagues of the selected league's sport (empty on Home and where there is only one).
    private var siblings: [League] {
        guard let league else { return [] }
        let all = LeagueSwipe.siblings(of: league, visible: store.visibleLeagues,
                                       moved: UserDefaults.standard.bool(forKey: "leagueOrderMoved"))
        return all.count > 1 && all.contains(league) ? all : []
    }

    /// The league a swipe in this direction leads to.
    private func neighbour(_ distance: CGFloat) -> League? {
        let list = siblings
        guard distance != 0, let league, let i = list.firstIndex(of: league) else { return nil }
        let next = distance < 0 ? i + 1 : i - 1
        return list.indices.contains(next) ? list[next] : nil
    }

    private var pageShift: CGFloat {
        let drag: CGFloat = neighbour(swipe) == nil ? swipe * 0.2 : swipe
        return drag + slideIn
    }

    /// The hint comes in from the edge the next league is on.
    private var hintShift: CGFloat {
        let hidden: CGFloat = max(0, 150 - abs(swipe))
        return swipe < 0 ? hidden : -hidden
    }

    private var hintOpacity: Double {
        let part: CGFloat = abs(swipe) / 90
        return Double(min(part, 1))
    }

    private var swipeableContent: some View {
        let list = siblings
        return VStack(alignment: .leading, spacing: 10) {
            if let league, let i = list.firstIndex(of: league) { LeagueDots(count: list.count, index: i) }
            VStack(alignment: .leading, spacing: 16) { content }
                // At the first and last league the page only gives a little.
                .offset(x: pageShift)
                .overlay(alignment: swipe < 0 ? .topTrailing : .topLeading) {
                    if let next = neighbour(swipe) {
                        SwipeHint(league: next)
                            .offset(x: hintShift, y: 60)
                            .opacity(hintOpacity)
                    }
                }
        }
        .background(HorizontalPan(enabled: !list.isEmpty && !menuOpen,
                                  changed: { swipe = $0 },
                                  ended: { distance, speed in finishSwipe(distance, speed: speed) }))
    }

    private func finishSwipe(_ distance: CGFloat, speed: CGFloat) {
        let far = abs(distance) > 90 || (abs(distance) > 30 && abs(speed) > 500 && speed * distance > 0)
        guard far, let next = neighbour(distance) else {
            withAnimation(.snappy) { swipe = 0 }
            return
        }
        swipe = 0
        slideIn = distance < 0 ? 140 : -140
        selected = next.id
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.snappy) { slideIn = 0 }
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 10) {
            if let league {
                // League pages: the league is the title; the switcher shows just its icon.
                LeagueIcon(league: league, size: 32)
                // Never cut off: smaller first, then two lines ("UEFA European Championship").
                ViewThatFits(in: .horizontal) {
                    Text(league.name).font(.scaled(size: 28, weight: .heavy)).lineLimit(1)
                    Text(league.name).font(.scaled(size: 22, weight: .heavy)).lineLimit(1)
                    Text(league.name).font(.scaled(size: 21, weight: .heavy)).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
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
        } label: {
            Image(systemName: "ellipsis")
                .font(.headline)
                .frame(width: 40, height: 40)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 1))
        }
        .accessibilityLabel("Search and leagues")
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
struct GameSheet: View {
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
