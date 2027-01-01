import SwiftUI
import UIKit

enum MenuSheet: String, Identifiable {
    case search, edit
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
                        // Every name when they fit, otherwise how many there are. Never cut off.
                        ViewThatFits(in: .horizontal) {
                            Text(g.leagues.map(\.short).joined(separator: " · ")).lineLimit(1)
                            Text("\(g.leagues.count) competitions").lineLimit(1)
                        }
                        .font(.caption.weight(.semibold)).foregroundStyle(Theme.secondary)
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
