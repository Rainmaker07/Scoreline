import SwiftUI
import WidgetKit

@main
struct ScorelineWatchWidgetsBundle: WidgetBundle {
    var body: some Widget { NextGameComplication() }
}

struct GameEntry: TimelineEntry {
    let date: Date
    let game: WidgetGameData?
}

struct GameProvider: TimelineProvider {
    private static let example = WidgetGameData(
        id: "0", leagueId: "nba", state: 2, date: Date(), status: "Final", leftName: "Kings", rightName: "Magic",
        leftScore: "103", rightScore: "136", leftLogo: nil, rightLogo: nil, favKey: "", leftAbbr: "SAC", rightAbbr: "ORL")

    func placeholder(in context: Context) -> GameEntry { GameEntry(date: Date(), game: Self.example) }

    func getSnapshot(in context: Context, completion: @escaping (GameEntry) -> Void) {
        completion(GameEntry(date: Date(), game: Snapshot.pick(WidgetShare.loadGames()) ?? (context.isPreview ? Self.example : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GameEntry>) -> Void) {
        Task {
            let now = Date()
            var games = WidgetShare.loadGames()
            // Only a game that is on needs a request; the watch app supplies the rest.
            for i in games.indices where Snapshot.isOn(games[i], now) {
                if let fresh = await Snapshot.update(games[i]) { games[i] = fresh }
            }
            // Keeps a finished game finished, so it isn't asked for again.
            if games != WidgetShare.loadGames() { WidgetShare.saveGames(games) }
            let shown = Snapshot.pick(games, now: now)
            var next = now.addingTimeInterval(2 * 3600)
            if games.contains(where: { Snapshot.isOn($0, now) }) {
                next = now.addingTimeInterval(10 * 60)
            } else if let start = games.filter({ $0.state == 0 && $0.date > now }).map(\.date).min() {
                next = min(next, start.addingTimeInterval(120))
            }
            completion(Timeline(entries: [GameEntry(date: now, game: shown)], policy: .after(next)))
        }
    }
}

struct GameComplicationView: View {
    let entry: GameEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let g = entry.game { content(g) } else { empty }
        }
        .containerBackground(for: .widget) { Color.clear }
        .widgetURL(entry.game?.link)
    }

    @ViewBuilder private var empty: some View {
        switch family {
        case .accessoryRectangular: Text("Follow a team in Scoreline on your iPhone.").font(.caption)
        case .accessoryInline: Text("Scoreline")
        default: Image(systemName: "sportscourt.fill")
        }
    }

    private func when(_ g: WidgetGameData) -> String {
        g.state == 0 && g.status.isEmpty ? Snapshot.when(g.date) : g.status
    }

    private func score(_ g: WidgetGameData) -> String { "\(g.leftScore)–\(g.rightScore)" }

    @ViewBuilder private func content(_ g: WidgetGameData) -> some View {
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                line(g.leftLogo, g.leftName, g.leftScore)
                line(g.rightLogo, g.rightName, g.rightScore)
                Text(when(g)).font(.caption2.weight(.semibold)).foregroundStyle(g.state == 1 ? Color.red : Color.secondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryInline:
            Text(g.state == 0 ? "\(g.leftName) – \(g.rightName) \(when(g))" : "\(g.leftName) \(score(g)) \(g.rightName)")
        case .accessoryCorner:
            Text(g.state == 0 ? Fmt.time(g.date) : score(g))
                .font(.headline.weight(.heavy)).minimumScaleFactor(0.5)
                .widgetLabel("\(g.leftAbbr ?? g.leftName) – \(g.rightAbbr ?? g.rightName)")
        default:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    if g.state == 0 {
                        Text(g.leftAbbr ?? "").font(.system(size: 11, weight: .bold))
                        Text(Calendar.current.isDateInToday(g.date) ? Fmt.time(g.date) : Fmt.numeric(g.date)).font(.system(size: 12, weight: .heavy))
                        Text(g.rightAbbr ?? "").font(.system(size: 11, weight: .bold))
                    } else {
                        Text("\(g.leftAbbr ?? "") \(g.leftScore)").font(.system(size: 12, weight: .bold))
                        Text("\(g.rightAbbr ?? "") \(g.rightScore)").font(.system(size: 12, weight: .bold))
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(4)
            }
        }
    }

    private func line(_ logo: String?, _ name: String, _ score: String) -> some View {
        HStack(spacing: 4) {
            if let image = SharedStore.logo(file: logo) {
                Image(uiImage: image).resizable().scaledToFit().frame(width: 16, height: 16)
            }
            Text(name).font(.headline).lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 2)
            Text(score).font(.headline).monospacedDigit()
        }
    }
}

struct NextGameComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextGame", provider: GameProvider()) { entry in GameComplicationView(entry: entry) }
            .configurationDisplayName("My teams")
            .description("The live score, next game or last result of the teams you follow.")
            .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}
