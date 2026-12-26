import SwiftUI

/// A row of league icons under the title: one tap to switch.
struct LeagueStrip: View {
    @Binding var selected: String
    @EnvironmentObject private var store: AppStore

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    chip(id: "home", name: "Home") { Image(systemName: "house.fill").font(.body) }
                    ForEach(store.visibleLeagues) { l in
                        chip(id: l.id, name: l.name) { LeagueIcon(league: l, size: 24) }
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
