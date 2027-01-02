import Foundation

enum ScoreTab: String, CaseIterable {
    case yesterday = "Yesterday", today = "Today", upcoming = "Upcoming"
}

/// Loads games for a league: one day, or the next 10 days.
enum GameFeed {
    /// Today's games, plus yesterday's late ones that are still running or only just over.
    static func onToday(_ g: Game) -> Bool {
        Calendar.current.isDateInToday(g.date) || g.state == .live
            || (g.state == .post && !g.isCalledOff && Date().timeIntervalSince(g.date) < 3.5 * 3600)
    }

    static func load(_ league: League, tab: ScoreTab) async throws -> [Game] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        // ESPN groups games by US date; we group by the local calendar day, so
        // fetch the neighbouring ESPN day too and filter by local date.
        func day(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: today)! }
        if league.source.wholeSchedule {
            let all = try await league.source.schedule(league)
            switch tab {
            case .yesterday:
                let recent = all.filter { cal.isDate($0.date, inSameDayAs: day(-1)) }
                if !recent.isEmpty { return recent }
                // Not every day has games: the last finished round then.
                let done = all.filter { $0.state == .post && $0.date < today }
                guard let last = done.map(\.date).max() else { return [] }
                return done.filter { last.timeIntervalSince($0.date) < 4 * 86_400 }
            case .today:
                return all.filter(onToday)
            case .upcoming:
                let next = all.filter { $0.date >= day(1) }
                guard let first = next.map(\.date).min() else { return [] }
                return next.filter { $0.date.timeIntervalSince(first) < 14 * 86_400 }
            }
        }
        switch tab {
        case .yesterday:
            return try await days(league, [day(-2), day(-1)]).filter { cal.isDate($0.date, inSameDayAs: day(-1)) }
        case .today:
            return try await days(league, [day(-1), day(0)]).filter(onToday)
        case .upcoming:
            return try await days(league, (0...7).map(day)).filter { $0.date >= day(1) }
        }
    }

    /// The games of one local day.
    static func on(_ league: League, day: Date) async throws -> [Game] {
        let cal = Calendar.current
        let around = [-1, 0, 1].compactMap { cal.date(byAdding: .day, value: $0, to: day) }
        return try await days(league, around).filter { cal.isDate($0.date, inSameDayAs: day) }
    }

    /// Single-day requests in parallel (ESPN refuses date ranges for team sports).
    static func days(_ league: League, _ dates: [Date]) async throws -> [Game] {
        let source = league.source
        if source.wholeSchedule {
            let wanted = Set(dates.map { Calendar.current.startOfDay(for: $0) })
            return try await source.schedule(league).filter { wanted.contains(Calendar.current.startOfDay(for: $0.date)) }
        }
        // One failing day no longer loses every day: each day is retried once, then skipped.
        // At most eight requests run at a time.
        var failures = 0
        let result = await withTaskGroup(of: [Game]?.self) { group -> [Game] in
            var all: [Game] = []
            var seen = Set<String>()
            var next = 0
            let fetch: @Sendable (Date) async -> [Game]? = { d in
                do {
                    return try await source.scoreboard(league, date: d)
                } catch is FetchError {
                    // The server's answer (HTTP already waited and retried where that helps).
                    return nil
                } catch {}
                if HTTP.savedOnly { return nil }
                try? await Task.sleep(nanoseconds: 400_000_000)
                return try? await source.scoreboard(league, date: d)
            }
            while next < min(8, dates.count) {
                let d = dates[next]
                group.addTask { await fetch(d) }
                next += 1
            }
            for await games in group {
                if let games { for g in games where seen.insert(g.id).inserted { all.append(g) } } else { failures += 1 }
                if next < dates.count {
                    let d = dates[next]
                    group.addTask { await fetch(d) }
                    next += 1
                }
            }
            return all.sorted { $0.date < $1.date }
        }
        if result.isEmpty && failures == dates.count && !dates.isEmpty {
            if league.provider == .espn, await HTTP.shared.isRefused("site.api.espn.com") { throw FetchError.refused }
            throw FetchError.status(503)
        }
        // From saved data: all days or nothing, so a half list isn't shown as the whole one.
        if failures > 0 && HTTP.savedOnly { throw FetchError.status(503) }
        return result
    }
}
