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
                Text(name).lineLimit(1).font(.scaled(size: 12, weight: .semibold))
                // Last resort (one long word such as "Timberwolves"): shrink, never "Timberwol…".
                Text(shortForm(name)).lineLimit(1).minimumScaleFactor(0.5).allowsTightening(true)
            }
            .font(.scaled(size: 14, weight: .semibold))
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
    /// No-spoiler mode: the result is not shown.
    var hidden = false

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
                    ScoreText(text: hidden ? "?" : l.score ?? "-", dim: !hidden && game.state == .post && ln < rn, size: size)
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
                    if hidden { Image(systemName: "eye.slash").font(.caption2).foregroundStyle(Theme.secondary) }
                }
            }
            .frame(width: 64)
            Group {
                if game.state == .pre {
                    RecordText(text: r.record)
                } else {
                    ScoreText(text: hidden ? "?" : r.score ?? "-", dim: !hidden && game.state == .post && rn < ln, size: size)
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
                Image(systemName: "star.fill").font(.scaled(size: 9)).foregroundStyle(.yellow).padding(.top, 6)
            }
        }
        .contentShape(Rectangle())
        .goalFeedback(game)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenSummary(game, favorite: favorite, hidden: hidden))
    }
}

/// What VoiceOver says for a match.
func spokenSummary(_ g: Game, favorite: Bool, hidden: Bool = false) -> String {
    let l = g.ordered.left, r = g.ordered.right
    let follow = favorite ? ", followed" : ""
    if hidden { return "\(l.name) against \(r.name), result hidden\(follow)" }
    if g.state == .pre {
        let when = g.isCalledOff ? g.statusText : "\(Fmt.day(g.date)) \(Fmt.time(g.date))"
        return "\(l.name) against \(r.name), \(when)\(follow)"
    }
    return "\(l.name) \(l.score ?? "0"), \(r.name) \(r.score ?? "0"), \(g.statusText)\(follow)"
}

private struct GoalFeedback: ViewModifier {
    let game: Game

    func body(content: Content) -> some View {
        let goals = (Int(game.home.score ?? "") ?? 0) + (Int(game.away.score ?? "") ?? 0)
        // A light tap when a football score goes up while the list is on screen.
        content.sensoryFeedback(.success, trigger: goals) { old, new in
            game.state == .live && game.league.family == .soccer && new > old
        }
    }
}

extension View {
    func goalFeedback(_ game: Game) -> some View { modifier(GoalFeedback(game: game)) }
}

/// The compact list: two lines per match, about twice as many on screen.
struct CompactGameRow: View {
    let game: Game
    var favorite = false
    var showDate = true
    var hidden = false

    var body: some View {
        let l = game.ordered.left
        let r = game.ordered.right
        HStack(spacing: 10) {
            VStack(spacing: 4) {
                line(l, other: r)
                line(r, other: l)
            }
            VStack(spacing: 1) {
                if game.state == .pre {
                    Text(game.isCalledOff ? game.statusText : Fmt.time(game.date))
                        .font(.footnote.weight(.bold)).monospacedDigit()
                    if showDate && !Calendar.current.isDateInToday(game.date) {
                        Text(Fmt.day(game.date)).font(.caption2).foregroundStyle(Theme.secondary)
                    }
                } else {
                    Text(game.statusText).font(.caption.weight(.semibold))
                        .foregroundStyle(game.state == .live ? Theme.live : Theme.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .frame(width: 62)
        }
        .padding(.vertical, 8)
        .overlay(alignment: .leading) {
            if favorite {
                Image(systemName: "star.fill").font(.scaled(size: 7)).foregroundStyle(.yellow).offset(x: -10)
            }
        }
        .contentShape(Rectangle())
        .goalFeedback(game)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenSummary(game, favorite: favorite, hidden: hidden))
    }

    private func line(_ side: Side, other: Side) -> some View {
        let dim = !hidden && game.state == .post && (Double(side.score ?? "") ?? 0) < (Double(other.score ?? "") ?? 0)
        return HStack(spacing: 8) {
            LogoView(url: side.logo, fallback: side.abbr.isEmpty ? side.short : side.abbr, size: 18)
            Text(tableName(side.short)).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 6)
            if game.state != .pre {
                Text(hidden ? "?" : side.score ?? "-").font(.headline.weight(.heavy)).monospacedDigit()
            }
        }
        .foregroundStyle(dim ? Theme.secondary : .white)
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
    /// The league's name under each match (lists that mix leagues).
    var showLeague = false
    @AppStorage("compactRows") private var compact = false
    @AppStorage(Spoilers.key) private var hideScores = false
    @ObservedObject private var spoilers = Spoilers.shared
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
                // A hidden result: the first tap shows it, the next one opens the match.
                let hidden = hideScores && g.state != .pre && spoilers.hides(g)
                Button { if hidden { spoilers.reveal(g.id) } else { openGame = g } } label: {
                    VStack(spacing: 0) {
                        if showLeague {
                            Text(g.league.name).font(.caption2.weight(.semibold)).foregroundStyle(Theme.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 8)
                        }
                        if compact {
                            CompactGameRow(game: g, favorite: favorites.contains(g.id), showDate: !showDayHeaders, hidden: hidden)
                        } else {
                            GameRow(game: g, favorite: favorites.contains(g.id), showDate: !showDayHeaders, hidden: hidden)
                            if !hidden { ScorersLine(game: g) }
                            if let note = g.note, !note.isEmpty,
                               g.league.family != .soccer || g.state != .post || note.contains("Penalties"), !(hidden && note.contains("Penalties")) {
                                Text(note).font(.caption).foregroundStyle(Theme.secondary).padding(.bottom, 10)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
                .contextMenu { MatchMenu(game: g) }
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

/// Yesterday / Today / Upcoming card, plus any day from the calendar.
struct ScoresCard: View {
    let league: League
    var refresh = 0
    @Binding var openGame: Game?
    @State private var tab: ScoreTab = .today
    /// A day picked in the calendar (nil: one of the three tabs).
    @State private var day: Date?
    @State private var picking = false
    @State private var nextMatch: Date?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(ScoreTab.allCases, id: \.self) { t in
                    Button { withAnimation(.snappy) { tab = t; day = nil } } label: {
                        Text(t.rawValue)
                            .font(.headline)
                            .foregroundStyle(t == tab && day == nil ? .white : Theme.secondary)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
                Button { picking = true } label: {
                    Image(systemName: "calendar")
                        .font(.headline)
                        .foregroundStyle(day == nil ? Theme.secondary : .white)
                        .frame(width: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Choose a day")
            }
            .padding(.vertical, 16)
            Divider().overlay(Theme.separator)
            if let day {
                dayBar(day)
                Loader(id: "\(league.id)-day-\(Int(day.timeIntervalSince1970))",
                       poll: { (games: [Game]) in scorePoll(games) },
                       savedFirst: true,
                       showsAge: true,
                       load: { try await GameFeed.on(league, day: day) }) { games in
                    if games.isEmpty {
                        empty("No games on \(Fmt.dayLong(day)).")
                    } else {
                        GameList(games: games, openGame: $openGame)
                    }
                }
            } else {
                Loader(id: "\(league.id)-\(tab.rawValue)",
                       poll: { (games: [Game]) in scorePoll(games) },
                       savedFirst: true,
                       showsAge: true,
                       load: { try await GameFeed.load(league, tab: tab) }) { games in
                    if games.isEmpty {
                        empty(emptyText)
                    } else {
                        GameList(games: games, openGame: $openGame, showDayHeaders: tab == .upcoming)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .sheet(isPresented: $picking) { calendar }
        .onAppear { if UserDefaults.standard.bool(forKey: "shotCalendar") { picking = true } }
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
            if !Task.isCancelled { nextMatch = await league.nextMatchDay() }
        }
    }

    private func empty(_ text: String) -> some View {
        VStack(spacing: 10) {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
            // Nothing today: say when the next one is, and go there on a tap.
            if tab != .yesterday, day == nil, let next = nextMatch {
                Button { withAnimation(.snappy) { day = Calendar.current.startOfDay(for: next) } } label: {
                    Text("Next match: \(Fmt.day(next))").font(.subheadline.weight(.bold))
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    private func dayBar(_ shown: Date) -> some View {
        func step(_ n: Int) { day = Calendar.current.date(byAdding: .day, value: n, to: shown) }
        return HStack {
            Button { step(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 34) }
                .accessibilityLabel("Previous day")
            Spacer()
            Text(Fmt.dayLong(shown)).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            Button { step(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 34) }
                .accessibilityLabel("Next day")
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    private var calendar: some View {
        NavigationStack {
            DatePicker("Day", selection: Binding(get: { day ?? Date() },
                                                 set: { day = Calendar.current.startOfDay(for: $0); picking = false }),
                       displayedComponents: .date)
                .datePickerStyle(.graphical)
                .environment(\.locale, Locale(identifier: "de_DE"))
                .padding()
                .navigationTitle("Choose a day")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { picking = false } } }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }

    private var emptyText: String {
        switch tab {
        case .yesterday: return "No games yesterday."
        case .today: return "No games today."
        case .upcoming: return "No games in the next 7 days."
        }
    }
}
