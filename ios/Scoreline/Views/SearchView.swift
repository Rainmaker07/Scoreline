import SwiftUI
import UIKit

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

    /// ESPN's hits and the app's own in one list: clubs and countries first, then people.
    private var results: [SearchIndex.Hit] {
        let remote: [SearchIndex.Hit] = hits.map { h -> SearchIndex.Hit in
            let isTeam = h.kind == "team"
            let route: Route = isTeam ? Route.team(leagueId: h.leagueId, teamId: h.entityId)
                                      : Route.player(leagueId: h.leagueId, playerId: h.entityId)
            return SearchIndex.Hit(id: "espn-\(h.id)", name: h.name, subtitle: h.subtitle, image: h.image,
                                   isTeam: isTeam, route: route)
        }
        let all = remote + local.filter { l in !hits.contains { $0.name.caseInsensitiveCompare(l.name) == .orderedSame } }
        return all.filter(\.isTeam) + all.filter { !$0.isTeam }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(results) { h in
                    Button { open(h.route) } label: {
                        row(name: h.name, subtitle: h.subtitle, image: h.image, isTeam: h.isTeam)
                    }
                }
                if hits.isEmpty && local.isEmpty && !query.isEmpty && !searching {
                    Text("No teams or players found.").foregroundStyle(Theme.secondary)
                }
            }
            .overlay { if searching && results.isEmpty { ProgressView() } }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Teams and players")
            .task(id: query) {
                let q = query.trimmingCharacters(in: .whitespaces)
                guard q.count >= 2 else { hits = []; local = []; searching = false; return }
                try? await Task.sleep(nanoseconds: 350_000_000)
                if Task.isCancelled { return }
                searching = true
                hits = []
                local = []
                await withTaskGroup(of: ([ESPN.SearchHit]?, [SearchIndex.Hit]?).self) { group in
                    group.addTask { (await ESPN.search(q), nil) }
                    group.addTask { (nil, await SearchIndex.search(q)) }
                    // Whichever answers first is shown first. A newer search shows its own results.
                    for await (remote, own) in group where !Task.isCancelled {
                        if let remote { hits = remote }
                        if let own { local = own }
                    }
                }
                if Task.isCancelled { return }
                searching = false
            }
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
}
