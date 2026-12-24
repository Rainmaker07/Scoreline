import Foundation

/// What the top card of the cycling page shows: the last finished race, this week's races and
/// the next ones, plus the Grand Tour that is being raced.
struct CyclingHub {
    let latest: WTRace?
    let week: [WTRace]
    let upcoming: [WTRace]
    let liveTour: Edition?

    static func load(_ now: Date = Date()) async throws -> CyclingHub {
        let cal = Calendar.current
        let year = cal.component(.year, from: now)
        var races = try await WorldTour.calendar(year)
        let today = cal.startOfDay(for: now)
        // Around New Year the next or the last race is in another season's calendar.
        if !races.contains(where: { ($0.start ?? .distantPast) > now }) {
            races += (try? await WorldTour.calendar(year + 1)) ?? []
        }
        if !races.contains(where: { $0.winner != nil && ($0.start ?? .distantFuture) <= now }) {
            races = ((try? await WorldTour.calendar(year - 1)) ?? []) + races
        }
        let dated = races.filter { $0.start != nil && $0.end != nil }
        let done = dated.filter { $0.winner != nil && ($0.start ?? now) <= now }
        let latest = done.max { ($0.end ?? now) < ($1.end ?? now) }
        // Everything raced between three days ago and in six days.
        let from = cal.date(byAdding: .day, value: -3, to: today) ?? today
        let to = cal.date(byAdding: .day, value: 6, to: today) ?? today
        let week = dated.filter { ($0.end ?? now) >= from && ($0.start ?? now) <= to }
        let upcoming = dated.filter { ($0.start ?? now) > now }.sorted { ($0.start ?? now) < ($1.start ?? now) }
        var tour: Edition?
        if let live = dated.first(where: { $0.isGrandTour && $0.isLive }) {
            let e = try? await CyclingService.load(WorldTour.def(for: live), year: live.year)
            if let e, !e.stages.isEmpty, e.winner == nil { tour = e }
        }
        return CyclingHub(latest: latest, week: week, upcoming: Array(upcoming.prefix(4)), liveTour: tour)
    }

    /// The first three of a finished race (stage races: the overall classification).
    static func podium(_ race: WTRace) async throws -> [PodiumPlace] {
        if race.isOneDay { return PodiumPlace.top(try await WorldTour.oneDay(race).results) }
        let e = try await CyclingService.load(WorldTour.def(for: race), year: race.year)
        return PodiumPlace.top(e.classifications[.gc] ?? [])
    }
}
