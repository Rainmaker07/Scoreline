import SwiftUI

/// The order of the icon bar: by sport, football by country, each from the top division down.
enum LeagueBar {
    private static let order: [[String]] = [
        ["bl1", "bl2", "bl3", "dfb"], ["epl", "champ", "fac"], ["laliga"], ["seriea"], ["ligue1"],
        ["ucl", "uel", "uecl"], ["wc", "euro", "unl", "afcon", "afconq", "copa", "friendly"],
        ["nba", "bbl", "euroleague", "eurocup", "bcl", "fibawc"], ["mlb"], ["prem"], ["atp"], ["cycling"], ["f1"],
    ]

    /// `moved`: leagues were dragged in Edit Leagues, so their order within a group counts.
    static func groups(_ visible: [League], moved: Bool) -> [[League]] {
        var out = order.compactMap { group -> [League]? in
            let mine = visible.filter { group.contains($0.id) }
            if mine.isEmpty { return nil }
            return moved ? mine : group.compactMap { id in mine.first { $0.id == id } }
        }
        let rest = visible.filter { l in !order.contains { $0.contains(l.id) } }
        if !rest.isEmpty { out.append(rest) }
        return out
    }
}

/// A row of league icons under the title: one tap to switch.
struct LeagueStrip: View {
    @Binding var selected: String
    @EnvironmentObject private var store: AppStore

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    chip(id: "home", name: "Home") { Image(systemName: "house.fill").font(.body) }
                    let groups = LeagueBar.groups(store.visibleLeagues, moved: UserDefaults.standard.bool(forKey: "leagueOrderMoved"))
                    ForEach(groups, id: \.first?.id) { group in
                        Capsule().fill(.white.opacity(0.3)).frame(width: 1.5, height: 26)
                        ForEach(group) { l in
                            chip(id: l.id, name: l.name) { LeagueIcon(league: l, size: 24) }
                        }
                    }
                }
                .padding(.horizontal, 2)
            }
            .onAppear { proxy.scrollTo(selected, anchor: .center) }
            .onChange(of: selected) { _, id in withAnimation(.snappy) { proxy.scrollTo(id, anchor: .center) } }
        }
    }

    private func chip<Icon: View>(id: String, name: String, @ViewBuilder icon: () -> Icon) -> some View {
        Button { selected = id } label: {
            icon()
                .frame(width: 44, height: 44)
                .background(selected == id ? Color.white.opacity(0.22) : Color.white.opacity(0.07), in: Circle())
                .overlay(Circle().stroke(.white.opacity(selected == id ? 0.6 : 0), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .id(id)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected == id ? .isSelected : [])
    }
}
