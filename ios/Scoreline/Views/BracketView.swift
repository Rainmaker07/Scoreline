import SwiftUI

/// Knockout bracket: rounds side by side, each tie with both teams and the aggregate or
/// series score; winners in bold. Tapping a tie opens its games.
struct BracketSection: View {
    let league: League
    var refresh = 0

    var body: some View {
        Loader(id: "bracket-\(league.id)-\(refresh)",
               poll: { (rounds: [BracketRound]) -> TimeInterval? in
                   rounds.flatMap(\.ties).flatMap(\.games).compactMap { gamePoll($0.state, start: $0.date, live: 60) }.min()
               },
               load: { try await Brackets.load(league) }) { rounds in
            if rounds.isEmpty || rounds.allSatisfy({ $0.ties.allSatisfy(\.isPlaceholder) }) && league.family != .soccer {
                MessageCard(text: "No knockout games yet.")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(rounds) { r in
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(r.name.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(Theme.secondary)
                                        .lineLimit(1).padding(.bottom, 8)
                                    if r.ties.isEmpty {
                                        Spacer(minLength: 4)
                                        placeholder
                                        Spacer(minLength: 4)
                                    }
                                    ForEach(r.ties) { t in
                                        Spacer(minLength: 4)
                                        if t.isPlaceholder {
                                            placeholder
                                        } else {
                                            NavigationLink {
                                                BracketTieView(league: league, tie: t)
                                            } label: { cell(t) }
                                                .buttonStyle(.plain)
                                        }
                                        Spacer(minLength: 4)
                                    }
                                }
                                .frame(width: 128)
                                .frame(maxHeight: .infinity)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    Text(league.family == .soccer ? "Two-legged ties show the aggregate score." : "Series wins.")
                        .font(.caption2).foregroundStyle(Theme.tertiary)
                }
                .card(padding: 12)
            }
        }
    }

    private var placeholder: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("TBD").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondary)
            Text("TBD").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondary)
        }
        .padding(8)
        .frame(width: 128, alignment: .leading)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func cell(_ t: BracketTie) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            line(t.a, score: t.scoreA, won: t.winner == 0, lost: t.winner == 1)
            line(t.b, score: t.scoreB, won: t.winner == 1, lost: t.winner == 0)
        }
        .padding(8)
        .frame(width: 128, alignment: .leading)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func line(_ s: Side, score: Int?, won: Bool, lost: Bool) -> some View {
        HStack(spacing: 6) {
            LogoView(url: s.logo, fallback: s.abbr, size: 18)
            Text(s.abbr.isEmpty ? s.short : s.abbr).font(.footnote.weight(won ? .heavy : .semibold)).lineLimit(1)
                .foregroundStyle(lost ? Theme.secondary : .white)
            Spacer(minLength: 2)
            if let score { Text("\(score)").font(.footnote.weight(.heavy)).monospacedDigit().foregroundStyle(lost ? Theme.secondary : .white) }
        }
    }
}

/// A tie's or series' games.
struct BracketTieView: View {
    let league: League
    let tie: BracketTie
    @State private var openGame: Game?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    side(tie.a, won: tie.winner == 0)
                    Text(tie.scoreA.map { "\($0)–\(tie.scoreB ?? 0)" } ?? "vs").font(.system(size: 36, weight: .heavy)).monospacedDigit()
                    side(tie.b, won: tie.winner == 1)
                }
                .padding(.top, 10)
                GameList(games: tie.games, openGame: $openGame, showDayHeaders: true)
                    .padding(.horizontal, 14)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .background(PageBackground())
        .navigationTitle("\(tie.a.abbr) v \(tie.b.abbr)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .sheet(item: $openGame) { g in
            NavigationStack { GameDetailView(game: g).navigationDestination(for: Route.self) { RouteView(route: $0) } }
                .presentationBackground { PageBackground(color: g.league.color) }
                .environment(\.pageColor, g.league.color)
        }
    }

    private func side(_ s: Side, won: Bool) -> some View {
        VStack(spacing: 6) {
            LogoView(url: s.logo, fallback: s.abbr, size: 52)
            Text(s.short).font(.subheadline.weight(won ? .heavy : .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }
}
