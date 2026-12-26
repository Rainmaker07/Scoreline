import SwiftUI

/// No-spoiler mode: results stay hidden until tapped (Settings → Scores).
final class Spoilers: ObservableObject {
    static let shared = Spoilers()
    static let key = "hideScores"
    /// Games shown after a tap (until the app is restarted).
    @Published private(set) var revealed: Set<String> = []

    static var on: Bool { UserDefaults.standard.bool(forKey: key) }

    func reveal(_ id: String) { revealed.insert(id) }

    /// True while the result of this game must not be shown.
    func hides(_ g: Game) -> Bool {
        guard Self.on, !revealed.contains(g.id), !g.isCalledOff else { return false }
        // A game opened from a link may still say "not started": go by the clock too.
        return g.state != .pre || g.date <= Date()
    }
}

/// The match page while its result is hidden.
struct SpoilerCover: View {
    let game: Game
    let dismiss: () -> Void

    var body: some View {
        let l = game.ordered.left, r = game.ordered.right
        VStack(spacing: 18) {
            HStack {
                Spacer()
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.headline).frame(width: 34, height: 34)
                        .background(.white.opacity(0.18), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            if !l.short.isEmpty || !r.short.isEmpty {
                HStack(alignment: .top) {
                    TeamColumn(side: l, logoSize: 72)
                    Text("v").font(.title2.weight(.bold)).padding(.top, 24)
                    TeamColumn(side: r, logoSize: 72)
                }
            }
            Text("Result hidden").font(.title3.weight(.bold))
            Text("No-spoiler mode is on.").font(.subheadline).foregroundStyle(.white.opacity(0.75))
            Button("Show result") { Spoilers.shared.reveal(game.id) }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
        }
        .padding(20)
    }
}
