import SwiftUI

/// How often a list of games looks again: often while one is on, rarely when nothing is due.
func scorePoll(_ games: [Game]) -> TimeInterval {
    if games.contains(where: { $0.state == .live }) { return 20 }
    let now = Date()
    let due = games.filter { $0.state == .pre && !$0.isCalledOff }.map { $0.date.timeIntervalSince(now) }
    if due.contains(where: { $0 < 900 && $0 > -4 * 3600 }) { return 30 }
    if let next = due.filter({ $0 > 0 }).min() { return min(max(next - 600, 60), 1200) }
    return 1200
}

struct TeamColumn: View {
    let side: Side
    var logoSize: CGFloat = 40
    var showRecord = false

    var body: some View {
        VStack(spacing: 5) {
            LogoView(url: side.logo, fallback: side.abbr.isEmpty ? side.short : side.abbr, size: logoSize)
            // One line, never cut: the name shrinks a little, else a short form
            // ("Slavia Praha" -> "S. Praha").
            let name = tableName(side.short)
            ViewThatFits(in: .horizontal) {
                Text(name).lineLimit(1)
                Text(name).lineLimit(1).font(.system(size: 12, weight: .semibold))
                // Last resort (one long word such as "Timberwolves"): shrink, never "Timberwol…".
                Text(shortForm(name)).lineLimit(1).minimumScaleFactor(0.5).allowsTightening(true)
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white.opacity(0.85))
            if showRecord, let r = side.record, !r.isEmpty {
                Text(r).font(.caption).foregroundStyle(Theme.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct StatusLine: View {
    let state: GameState
    let text: String

    var body: some View {
        // "3:24 - 4th" fits the narrow status column as two lines: clock, then period.
        HStack(spacing: 5) {
            if state == .live { LivePulse() }
            Text(text.replacingOccurrences(of: " - ", with: "\n").replacingOccurrences(of: " · ", with: "\n"))
                .multilineTextAlignment(.center)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(state == .live ? Theme.live : .white)
        .lineLimit(2)
        .minimumScaleFactor(0.7)
    }
}

/// One score, never wrapping or truncating: three-digit scores start smaller,
/// and anything that still doesn't fit shrinks instead of showing "1…".
struct ScoreText: View {
    let text: String
    let dim: Bool
    var size: CGFloat = 44

    var body: some View {
        let fitted = text.count >= 3 ? size * 0.8 : size
        Text(text)
            .font(.score(fitted))
            .monospacedDigit()
            .foregroundStyle(dim ? Theme.secondary.opacity(0.75) : .white)
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .allowsTightening(true)
    }
}

/// A team's record in place of the score before kick-off.
struct RecordText: View {
    let text: String?
    var body: some View {
        Text(text ?? "")
            .font(.subheadline)
            .foregroundStyle(Theme.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

/// Apple Sports-style game row: logo/name, score, status, score, logo/name.
struct GameRow: View {
    let game: Game
    var big = false
    var favorite = false
    /// False when a day header above already shows the date.
    var showDate = true

    var body: some View {
        let l = game.ordered.left
        let r = game.ordered.right
        let ln = Double(l.score ?? "") ?? 0
        let rn = Double(r.score ?? "") ?? 0
        let size: CGFloat = big ? 56 : 44
        // iPhone 13: ~330pt per row = 2×78 (teams) + 64 (status) + 2×~50 (scores).
        HStack(spacing: 4) {
            TeamColumn(side: l, logoSize: big ? 64 : 40)
                .frame(width: big ? 92 : 78)
            Group {
                if game.state == .pre {
                    RecordText(text: l.record)
                } else {
                    ScoreText(text: l.score ?? "-", dim: game.state == .post && ln < rn, size: size)
                }
            }
            .frame(maxWidth: .infinity)
            .layoutPriority(1)
            VStack(spacing: 3) {
                if game.state == .pre {
                    Text(game.isCalledOff ? game.statusText : Fmt.time(game.date))
                        .font(.headline.weight(.bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if showDate && !Calendar.current.isDateInToday(game.date) {
                        Text(Fmt.day(game.date)).font(.caption).foregroundStyle(Theme.secondary)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                } else {
                    StatusLine(state: game.state, text: game.statusText)
                }
            }
            .frame(width: 64)
            Group {
                if game.state == .pre {
                    RecordText(text: r.record)
                } else {
                    ScoreText(text: r.score ?? "-", dim: game.state == .post && rn < ln, size: size)
                }
            }
            .frame(maxWidth: .infinity)
            .layoutPriority(1)
            TeamColumn(side: r, logoSize: big ? 64 : 40)
                .frame(width: big ? 92 : 78)
        }
        .padding(.vertical, 14)
        .overlay(alignment: .topLeading) {
            if favorite {
                Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(.yellow).padding(.top, 6)
            }
        }
        .contentShape(Rectangle())
    }
}

/// Football scorers under a row.
struct ScorersLine: View {
    let game: Game
    var body: some View {
        let l = game.ordered.left
        let r = game.ordered.right
        let ls = game.scorers.filter { $0.teamId == l.id }
        let rs = game.scorers.filter { $0.teamId == r.id }
        if game.league.family == .soccer, !(ls.isEmpty && rs.isEmpty) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) { ForEach(ls, id: \.self) { Text("⚽ \($0.text)") } }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) { ForEach(rs, id: \.self) { Text("\($0.text) ⚽") } }
            }
            .font(.caption)
            .foregroundStyle(Theme.secondary)
            .padding(.bottom, 10)
        }
    }
}

/// A list of games inside one card, separated by hairlines.
struct GameList: View {
    let games: [Game]
    @Binding var openGame: Game?
    var showDayHeaders = false
    @EnvironmentObject private var store: AppStore

    var body: some View {
        let cal = Calendar.current
        // Sorted once per redraw (not again for every row).
        let followed = store.followedTeamKeys
        let favorites = Set(games.filter { followed.contains($0.league.teamKey($0.home.id)) || followed.contains($0.league.teamKey($0.away.id)) }.map(\.id))
        let list = sorted(favorites)
        VStack(spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.element.id) { i, g in
                let newDay = i == 0 || !cal.isDate(g.date, inSameDayAs: list[i - 1].date)
                if showDayHeaders && newDay {
                    Text(Fmt.dayLong(g.date))
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 14)
                } else if i > 0 {
                    Divider().overlay(Theme.separator)
                }
                Button { openGame = g } label: {
                    VStack(spacing: 0) {
                        GameRow(game: g, favorite: favorites.contains(g.id), showDate: !showDayHeaders)
                        ScorersLine(game: g)
                        if let note = g.note, !note.isEmpty,
                           g.league.family != .soccer || g.state != .post || note.contains("Penalties") {
                            Text(note).font(.caption).foregroundStyle(Theme.secondary).padding(.bottom, 10)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func sorted(_ favorites: Set<String>) -> [Game] {
        if showDayHeaders { return games.sorted { $0.date < $1.date } }
        return games.sorted { a, b in
            let fa = favorites.contains(a.id), fb = favorites.contains(b.id)
            if fa != fb { return fa }
            return (a.state.sortRank, a.date) < (b.state.sortRank, b.date)
        }
    }
}

/// Yesterday / Today / Upcoming card, like Apple Sports.
struct ScoresCard: View {
    let league: League
    var refresh = 0
    @Binding var openGame: Game?
    @State private var tab: ScoreTab = .today

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                ForEach(ScoreTab.allCases, id: \.self) { t in
                    Button { withAnimation(.snappy) { tab = t } } label: {
                        Text(t.rawValue)
                            .font(.headline)
                            .foregroundStyle(t == tab ? .white : Theme.secondary)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 16)
            Divider().overlay(Theme.separator)
            Loader(id: "\(league.id)-\(tab.rawValue)",
                   poll: { (games: [Game]) in scorePoll(games) },
                   savedFirst: true,
                   load: { try await GameFeed.load(league, tab: tab) }) { games in
                if games.isEmpty {
                    Text(emptyText)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                } else {
                    GameList(games: games, openGame: $openGame, showDayHeaders: tab == .upcoming)
                }
            }
        }
        .padding(.horizontal, 14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .task(id: "\(league.id)-\(refresh)") {
            // Load the other two tabs in the background so switching is instant.
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            for t in ScoreTab.allCases where t != tab {
                if Task.isCancelled { return }
                if let games = try? await GameFeed.load(league, tab: t) {
                    LoaderMemory.set("\(league.id)-\(t.rawValue)", games)
                    ImageStore.shared.prefetch(games.flatMap { [$0.home.logo, $0.away.logo] }.compactMap { $0 })
                }
            }
        }
    }

    private var emptyText: String {
        switch tab {
        case .yesterday: return "No games yesterday."
        case .today: return "No games today."
        case .upcoming: return "No games in the next 7 days."
        }
    }
}
