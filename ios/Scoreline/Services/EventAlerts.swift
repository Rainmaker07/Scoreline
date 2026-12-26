import Foundation
import UserNotifications

/// Alerts for tennis players, riders, cycling and Formula 1. They come from this iPhone only:
/// start reminders are scheduled ahead, results arrive when the app gets to check.
extension AlertEngine {
    private static let sentKey = "eventAlertsSent"

    func checkEvents(_ subs: [AlertSubscription]) async {
        guard authorized else { return }
        await checkTennis(subs.filter { $0.kind == .tennisPlayer })
        if let s = subs.first(where: { $0.kind == .competition && $0.leagueId == "f1" }) { await checkFormulaOne(s) }
        let riders = subs.filter { $0.kind == .rider }
        let cycling = subs.first { $0.kind == .competition && $0.leagueId == "cycling" }
        if cycling != nil || !riders.isEmpty { await checkCycling(cycling, riders: riders) }
    }

    /// Sends a result once.
    private func announce(_ id: String, title: String, body: String) async {
        var sent = UserDefaults.standard.stringArray(forKey: Self.sentKey) ?? []
        guard !sent.contains(id) else { return }
        sent.append(id)
        UserDefaults.standard.set(Array(sent.suffix(200)), forKey: Self.sentKey)
        await post(id: id, title: title, body: body)
    }

    /// A notification at `fire`, set again only when the time changed.
    private func remind(_ id: String, at fire: Date, title: String, body: String, league: String, teams: [String] = []) async {
        guard fire > Date(), fire < Date().addingTimeInterval(7 * 86_400) else { return }
        let center = UNUserNotificationCenter.current()
        let identifier = "reminder-\(id)"
        let waiting = await center.pendingNotificationRequests().first { $0.identifier == identifier }
        if let set = (waiting?.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate(), abs(set.timeIntervalSince(fire)) < 90 { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        c.userInfo = ["league": league, "teams": teams]
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        try? await center.add(UNNotificationRequest(identifier: identifier, content: c,
                                                     trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
    }

    // MARK: Tennis

    private func checkTennis(_ players: [AlertSubscription]) async {
        guard !players.isEmpty, let url = URL(string: "\(ESPN.site)/tennis/atp/scoreboard"),
              let d = try? await HTTP.shared.json(url, maxAge: 120) else { return }
        for event in d["events"].array {
            let matches = ESPN.tennisEvent(event, grouping: "mens-singles").matches
            let tournament = event["name"].str
            for m in matches where abs(m.date.timeIntervalSinceNow) < 2 * 86_400 {
                for s in players {
                    guard let me = m.players.first(where: { $0.id == s.entityId || $0.name == s.name }),
                          let other = m.players.first(where: { $0 != me }) else { continue }
                    let title = "\(me.name) v \(other.name)"
                    if m.state == .pre && s.prefs.reminder {
                        await remind("tennis-\(m.id)", at: m.date.addingTimeInterval(-15 * 60), title: title,
                                     body: "Due in 15 minutes · \(tournament)", league: "atp", teams: [s.entityId])
                    }
                    if m.state == .live && s.prefs.start {
                        await announce("tennis-start-\(m.id)", title: title, body: "Started · \(tournament)")
                    }
                    if m.state == .post && s.prefs.final && Date().timeIntervalSince(m.date) < 86_400 {
                        let sets = zip(me.sets, other.sets).map { "\($0.games):\($1.games)" }.joined(separator: " ")
                        let result = Spoilers.on ? title : "\(me.name) \(me.winner == true ? "beats" : "loses to") \(other.name)"
                        await announce("tennis-end-\(m.id)", title: result,
                                       body: Spoilers.on ? "Match over · \(tournament)" : "\(sets) · \(tournament)")
                    }
                }
            }
        }
    }

    // MARK: Formula 1

    private func checkFormulaOne(_ s: AlertSubscription) async {
        guard let races = try? await F1.races() else { return }
        let now = Date()
        if s.prefs.reminder {
            for race in races where race.date > now && race.date < now.addingTimeInterval(8 * 86_400) {
                for item in race.schedule where !item.name.localizedCaseInsensitiveContains("practice") {
                    await remind("f1-\(race.id)-\(item.name)", at: item.date.addingTimeInterval(-15 * 60),
                                 title: "\(item.name) · \(race.name)", body: "Starts in 15 minutes", league: "f1")
                }
            }
        }
        if s.prefs.final, let race = races.last(where: { $0.isFinished }), now.timeIntervalSince(race.date) < 2 * 86_400 {
            let top = await F1.podium(race)
            guard let winner = top.first else { return }
            await announce("f1-result-\(race.id)",
                           title: Spoilers.on ? "\(race.name) is over" : "\(winner.driver.name) wins the \(race.name)",
                           body: Spoilers.on ? "Formula 1" : top.map { "\($0.position). \($0.driver.short)" }.joined(separator: " · "))
        }
    }

    // MARK: Cycling

    private func checkCycling(_ competition: AlertSubscription?, riders: [AlertSubscription]) async {
        let now = Date()
        let cal = Calendar.current
        guard let races = try? await WorldTour.calendar(cal.component(.year, from: now)) else { return }
        if competition?.prefs.reminder == true {
            // Race days: the calendar has dates, not start times, so the note comes at 10:00.
            for race in races {
                guard let start = race.start, let end = race.end, end >= cal.startOfDay(for: now),
                      start < now.addingTimeInterval(7 * 86_400) else { continue }
                var day = max(cal.startOfDay(for: start), cal.startOfDay(for: now))
                var count = 0
                while day <= end && count < 7 {
                    if let fire = cal.date(byAdding: .hour, value: 10, to: day) {
                        let number = (cal.dateComponents([.day], from: cal.startOfDay(for: start), to: day).day ?? 0) + 1
                        await remind("cycling-\(race.id)-\(number)", at: fire, title: race.name,
                                     body: race.isOneDay ? "Race day" : "Day \(number) of the race", league: "cycling")
                    }
                    guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
                    day = next
                    count += 1
                }
            }
        }
        let recent = races.filter { r in
            guard r.winner != nil, let end = r.end else { return false }
            return now.timeIntervalSince(end) < 3 * 86_400 && end <= now
        }
        for race in recent {
            let podium = (try? await CyclingHub.podium(race)) ?? []
            if competition?.prefs.final == true, let winner = race.winner {
                await announce("cycling-result-\(race.id)",
                               title: Spoilers.on ? "\(race.name) is over" : "\(winner) wins \(race.name)",
                               body: Spoilers.on ? "UCI World Tour" : podium.map(\.name).joined(separator: " · "))
            }
            for s in riders where s.prefs.final {
                guard let i = podium.firstIndex(where: { $0.name.localizedCaseInsensitiveCompare(s.name) == .orderedSame }) else { continue }
                let place = ["wins", "is second in", "is third in"][min(i, 2)]
                await announce("cycling-rider-\(race.id)-\(s.entityId)",
                               title: Spoilers.on ? "\(race.name) is over" : "\(s.name) \(place) \(race.name)",
                               body: "UCI World Tour")
            }
        }
    }
}
