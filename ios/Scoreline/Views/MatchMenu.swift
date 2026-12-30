import ActivityKit
import EventKit
import SwiftUI

/// Long-press on a match: follow a team, Live Activity, share, calendar.
struct MatchMenu: View {
    let game: Game
    @ObservedObject private var store = AppStore.shared

    var body: some View {
        if game.league.isTeamSport && game.league.hasTeamPages {
            ForEach([game.ordered.left, game.ordered.right], id: \.id) { side in
                if !side.id.isEmpty {
                    let fav = Favorite(leagueId: game.leagueId, entityId: side.id, name: side.name, abbr: side.abbr, logo: side.logo)
                    let on = store.stored(fav) != nil
                    Button { store.toggle(fav) } label: {
                        Label(on ? "Unfollow \(side.short)" : "Follow \(side.short)", systemImage: on ? "star.slash" : "star")
                    }
                }
            }
        }
        if game.state != .post && !game.isCalledOff && game.league.isTeamSport && game.league.hasTeamPages {
            let on = store.isFollowing(match: game)
            Button { store.toggle(match: game) } label: {
                Label(on ? "Stop match alerts" : "Alert me about this match", systemImage: on ? "bell.slash" : "bell")
            }
        }
        let near = game.state == .live || (game.state == .pre && !game.isCalledOff && game.date.timeIntervalSinceNow < 3 * 3600)
        if near && game.league.hasTeamPages && ActivityAuthorizationInfo().areActivitiesEnabled {
            Button { Task { _ = await AlertEngine.shared.startActivity(for: game) } } label: {
                Label("Start Live Activity", systemImage: "bolt.badge.clock")
            }
        }
        ShareLink(item: MatchMenu.summary(game)) { Label("Share", systemImage: "square.and.arrow.up") }
        if game.state == .pre && !game.isCalledOff {
            Button { Task { await CalendarExport.add(game) } } label: {
                Label("Add to Calendar", systemImage: "calendar.badge.plus")
            }
        }
    }

    static func summary(_ g: Game) -> String {
        let l = g.ordered.left, r = g.ordered.right
        if g.state == .pre || Spoilers.shared.hides(g) {
            return "\(l.name) v \(r.name), \(Fmt.day(g.date)) \(Fmt.time(g.date)) (\(g.league.name))"
        }
        return "\(l.name) \(l.score ?? "0")–\(r.score ?? "0") \(r.name) (\(g.league.name), \(g.statusText))"
    }
}

/// Puts a match into the default calendar (only permission to add is asked for).
enum CalendarExport {
    @MainActor static func add(_ g: Game) async {
        let store = EKEventStore()
        guard (try? await store.requestWriteOnlyAccessToEvents()) == true else { return }
        let event = EKEvent(eventStore: store)
        event.title = "\(g.ordered.left.name) v \(g.ordered.right.name)"
        event.notes = g.league.name
        event.startDate = g.date
        event.endDate = g.date.addingTimeInterval(2 * 3600)
        event.url = URL(string: "scoreline://game/\(g.leagueId)/\(g.id)")
        event.calendar = store.defaultCalendarForNewEvents
        do {
            try store.save(event, span: .thisEvent)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}
