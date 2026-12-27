import SwiftUI

/// "What if": pick results for the coming matches and see where the table would end up.
struct WhatIfView: View {
    let league: League
    let groups: [StandingGroup]
    @Environment(\.dismiss) private var dismiss
    /// Game id -> 1 (home win), 0 (draw), 2 (away win).
    @State private var picks: [String: Int] = [:]

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                Loader(id: "\(league.id)-whatif", load: { try await upcoming() }) { games in
                    if games.isEmpty {
                        MessageCard(text: "No matches scheduled in the next three weeks.")
                    } else {
                        VStack(spacing: 14) {
                            matches(games)
                            ForEach(groups.filter { g in games.contains { involves($0, g) } }) { group in
                                table(group, games: games)
                            }
                            .id("tables")
                        }
                        .task {
                            // Screenshot of the build: a few picks, and the table they give.
                            guard let shot = UserDefaults.standard.string(forKey: "shotWhatIf") else { return }
                            for (i, g) in games.enumerated() { picks[g.id] = [1, 0, 2][i % 3] }
                            guard shot == "table" else { return }
                            try? await Task.sleep(nanoseconds: 1_000_000_000)
                            proxy.scrollTo("tables", anchor: .top)
                        }
                    }
                }
                .padding(16)
            }
            }
            .background(PageBackground(color: league.color))
            .navigationTitle("What if …?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Reset") { picks = [:] }.disabled(picks.isEmpty) }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
    }

    /// The next round: every unplayed match within five days of the first one.
    private func upcoming() async throws -> [Game] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        for week in 0..<3 {
            let days = (week * 7..<week * 7 + 7).compactMap { cal.date(byAdding: .day, value: $0, to: today) }
            let games = try await GameFeed.days(league, days).filter { $0.state == .pre && !$0.isCalledOff && !$0.isKnockout }
            if let first = games.map(\.date).min() {
                let more = (week * 7 + 7..<week * 7 + 12).compactMap { cal.date(byAdding: .day, value: $0, to: today) }
                let later = (try? await GameFeed.days(league, more)) ?? []
                var seen = Set<String>()
                return (games + later.filter { $0.state == .pre && !$0.isCalledOff })
                    .filter { $0.date < first.addingTimeInterval(5 * 86_400) && seen.insert($0.id).inserted }
                    .sorted { $0.date < $1.date }
            }
        }
        return []
    }

    private func involves(_ g: Game, _ group: StandingGroup) -> Bool {
        group.rows.contains { $0.id == g.home.id || $0.id == g.away.id }
    }

    private func matches(_ games: [Game]) -> some View {
        VStack(spacing: 0) {
            ForEach(games) { g in
                VStack(spacing: 6) {
                    HStack {
                        Text(tableName(g.home.short)).lineLimit(1).minimumScaleFactor(0.6)
                        Spacer()
                        Text("\(Fmt.day(g.date))").font(.caption2).foregroundStyle(Theme.secondary)
                        Spacer()
                        Text(tableName(g.away.short)).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .font(.subheadline.weight(.semibold))
                    Picker("Result", selection: Binding(get: { picks[g.id] ?? -1 }, set: { picks[g.id] = $0 })) {
                        Text("Home").tag(1)
                        Text("Draw").tag(0)
                        Text("Away").tag(2)
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.vertical, 8)
            }
        }
        .card()
    }

    private func table(_ group: StandingGroup, games: [Game]) -> some View {
        let before = sortRows(league, group.rows, divisions: false)
        var pending: [String: [Game]] = [:]
        for g in games {
            guard let pick = picks[g.id], pick >= 0 else { continue }
            var played = g
            played.home.score = pick == 1 ? "1" : "0"
            played.away.score = pick == 2 ? "1" : "0"
            pending[g.home.id, default: []].append(played)
            pending[g.away.id, default: []].append(played)
        }
        let after = applyFinished(before, pending: pending, headToHead: league.headToHead)
        let old = Dictionary(before.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        return VStack(spacing: 0) {
            if groups.count > 1 { Text(group.name).font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 6) }
            HStack {
                Text("#").frame(width: 26, alignment: .leading)
                Text("Team")
                Spacer()
                Text("P").frame(width: 28)
                Text("GD").frame(width: 36)
                Text("Pts").frame(width: 32)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.secondary)
            ForEach(Array(after.enumerated()), id: \.element.id) { i, row in
                let moved = (old[row.id] ?? i) - i
                HStack {
                    Text("\(i + 1)").frame(width: 26, alignment: .leading).monospacedDigit()
                    Text(tableName(row.short)).lineLimit(1).minimumScaleFactor(0.6)
                    if moved != 0 {
                        Image(systemName: moved > 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                            .font(.scaled(size: 8))
                            .foregroundStyle(moved > 0 ? .green : .red)
                            .accessibilityLabel(moved > 0 ? "up \(moved)" : "down \(-moved)")
                    }
                    Spacer()
                    Text(row.stats["gamesPlayed"] ?? "").frame(width: 28)
                    Text(row.stats["pointDifferential"] ?? "").frame(width: 36)
                    Text(row.stats["points"] ?? "").font(.subheadline.weight(.bold)).frame(width: 32)
                }
                .font(.subheadline)
                .monospacedDigit()
                .padding(.vertical, 6)
                .overlay(alignment: .top) { Divider().overlay(Theme.separator) }
            }
            Text("Each picked win counts as 1:0, a draw as 0:0.")
                .font(.caption2).foregroundStyle(Theme.secondary).padding(.top, 8)
        }
        .card()
    }
}
