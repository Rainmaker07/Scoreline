import SwiftUI
import Charts

// MARK: - Race page

/// A race: after the flag the post-race screen (podium, classification, fastest lap, pit stops,
/// tyre strategy, position chart, championship), before it the race-weekend screen (countdown,
/// sessions, results as Jolpica publishes them, circuit, championship).
struct F1RacePage: View {
    let race: F1.Race

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(race.name).font(.system(size: 26, weight: .heavy))
                    Text("\(race.circuit) · \(race.place)").font(.subheadline).foregroundStyle(Theme.secondary)
                    Text("\(Fmt.day(race.date)) · \(Fmt.time(race.date))").font(.subheadline.weight(.semibold))
                }
                .padding(.top, 8)
                if let lat = race.latitude, let lon = race.longitude, !race.isFinished,
                   race.date.timeIntervalSinceNow < 10 * 86400 {
                    WeatherCard(place: .point(lat, lon), start: race.date, live: race.isLive,
                                label: "at race start", spacing: 12)
                }
                if race.isFinished { F1PostRace(race: race) } else { F1Weekend(race: race) }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(PageBackground())
        .navigationTitle(race.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}

// MARK: - Shared pieces

private struct F1StatTile: View {
    let value: String
    let label: String
    var body: some View {
        VStack(spacing: 3) {
            Text(value).font(.title3.weight(.heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(label.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// The result table of a session (race, sprint or qualifying).
private struct F1SessionCard: View {
    let session: F1.Session
    var title: String?

    var body: some View {
        let isRace = session.name == "Race" || session.name == "Sprint"
        VStack(alignment: .leading, spacing: 0) {
            CardTitle(title ?? session.name).padding(.bottom, 6)
            ForEach(Array(session.rows.enumerated()), id: \.offset) { i, r in
                if i > 0 { Divider().overlay(Theme.separator) }
                NavigationLink { F1DriverPage(ref: r.driver) } label: { F1ResultRow(row: r, isRace: isRace) }.buttonStyle(.plain)
            }
        }
        .card()
    }
}

private struct F1ResultRow: View {
    let row: F1.Row
    let isRace: Bool

    /// "▲3" / "▼2" against the grid slot; empty when the grid is unknown or the driver did not finish.
    private var change: (text: String, color: Color)? {
        guard isRace, let g = Int(row.grid), g > 0, let p = Int(row.position) else { return nil }
        let d = g - p
        if d > 0 { return ("▲\(d)", .green) }
        if d < 0 { return ("▼\(-d)", .red) }
        return ("–", Theme.tertiary)
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(row.position).font(.subheadline.weight(.bold)).monospacedDigit().frame(width: 26, alignment: .leading)
            F1Avatar(wiki: row.driver.wiki, teamId: row.driver.teamId, team: row.team, nationality: row.driver.nationality, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(row.driver.name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    if row.fastest { Image(systemName: "stopwatch.fill").font(.caption2).foregroundStyle(.purple) }
                }
                Text(isRace && !row.grid.isEmpty ? "\(row.team) · grid \(row.grid)" : row.team)
                    .font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            if let c = change {
                Text(c.text).font(.caption.weight(.bold)).foregroundStyle(c.color).monospacedDigit()
            }
            VStack(alignment: .trailing, spacing: 2) {
                Text(row.detail).font(.footnote.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                if isRace, let p = Double(row.points), p > 0 {
                    Text("+\(row.points) pts").font(.caption2).foregroundStyle(Theme.secondary)
                }
            }
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }
}

/// Circuit picture, text and the last winners there.
private struct F1CircuitCard: View {
    let race: F1.Race

    private struct Info {
        let image: URL?
        let text: String?
        let winners: [F1.CircuitWinner]
    }

    var body: some View {
        Loader(id: "f1-circuit-\(race.id)", load: { () async throws -> Info in
            async let winners = F1.circuitWinners(race)
            let about = await F1.circuitInfo(race)
            let w = await winners
            if about == nil && w.isEmpty { throw FetchError.parse("No circuit information") }
            return Info(image: about?.image, text: about?.text, winners: w)
        }, content: { (info: Info) in
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(race.circuit)
                if let url = info.image {
                    CachedImage(url: url) {
                        $0.resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 190)
                    } placeholder: { Color.clear.frame(height: 0) }
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                if let t = info.text, !t.isEmpty {
                    Text(t).font(.footnote).foregroundStyle(Theme.secondary).lineLimit(6)
                }
                if !info.winners.isEmpty {
                    Text("PREVIOUS WINNERS").font(.caption2.weight(.bold)).foregroundStyle(Theme.secondary).padding(.top, 4)
                    ForEach(info.winners) { w in
                        HStack {
                            Text(w.season).font(.subheadline.weight(.bold)).monospacedDigit().frame(width: 44, alignment: .leading)
                            Text(w.driver).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Spacer(minLength: 6)
                            Text(w.team).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                        }
                    }
                }
            }
            .card()
        })
    }
}

/// Championship after the round: drivers or teams with the points the round brought.
private struct F1ChampionshipCard: View {
    let race: F1.Race
    let rows: [F1.Row]
    var limit = 10
    var title = "Championship"
    @State private var teams = false

    var body: some View {
        Loader(id: "f1-after-\(race.id)", load: { () async throws -> F1.AfterRace in
            guard let a = await F1.standingsAfter(race) else { throw FetchError.parse("No standings") }
            return a
        }, content: { (a: F1.AfterRace) in
            card(a)
        })
    }

    private func gained(_ s: F1.Standing) -> Double {
        if teams {
            return rows.filter { $0.driver.teamId == s.id }.compactMap { Double($0.points) }.reduce(0, +)
        }
        return Double(rows.first { $0.driver.id == s.id }?.points ?? "") ?? 0
    }

    private func card(_ a: F1.AfterRace) -> some View {
        let list = teams ? a.teams : a.drivers
        return VStack(alignment: .leading, spacing: 8) {
            CardTitle(title)
            if !a.teams.isEmpty {
                Picker("", selection: $teams) {
                    Text("Drivers").tag(false)
                    Text("Teams").tag(true)
                }
                .pickerStyle(.segmented)
            }
            ForEach(Array(list.prefix(limit))) { s in
                NavigationLink {
                    if teams, let t = s.teamRef { F1TeamPage(ref: t) } else if let d = s.driver { F1DriverPage(ref: d) }
                } label: { line(s) }
                .buttonStyle(.plain)
            }
        }
        .card()
    }

    private func line(_ s: F1.Standing) -> some View {
        let g = gained(s)
        return HStack(spacing: 10) {
            Text(s.position).font(.subheadline.weight(.bold)).monospacedDigit().frame(width: 24, alignment: .leading)
            if teams, let t = s.teamRef {
                F1TeamLogo(teamId: t.id, name: t.name, wiki: t.wiki, size: 30)
            } else if let d = s.driver {
                F1Avatar(wiki: d.wiki, teamId: d.teamId, team: d.team, nationality: d.nationality, size: 30)
            }
            Text(teams ? s.name : (s.driver?.short ?? s.name)).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 6)
            if g > 0 {
                Text("+\(g.formatted())").font(.caption.weight(.bold)).foregroundStyle(.green).monospacedDigit()
            }
            Text(s.points).font(.subheadline.weight(.semibold)).monospacedDigit().frame(width: 48, alignment: .trailing)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Post race

private struct F1PostRace: View {
    let race: F1.Race

    var body: some View {
        Loader(id: "f1-race-\(race.id)", poll: { (sessions: [F1.Session]) -> TimeInterval? in
                   // Until the result has been published.
                   race.isSettled || sessions.contains { $0.name == "Race" } ? nil : 300
               },
               load: { try await F1.sessions(race) }, content: { (sessions: [F1.Session]) in
            content(sessions)
        })
    }

    @ViewBuilder private func content(_ sessions: [F1.Session]) -> some View {
        let raceSession = sessions.first { $0.name == "Race" }
        if sessions.isEmpty {
            MessageCard(text: "No results available.", isError: false)
        }
        if let r = raceSession {
            F1PodiumCard(rows: Array(r.rows.prefix(3)))
            F1SessionCard(session: r, title: "Classification")
            F1FastestLapCard(rows: r.rows)
            F1PitStopCard(race: race, rows: r.rows)
            F1TyreCard(race: race, rows: r.rows)
            F1LapChartCard(race: race, rows: r.rows)
            F1ChampionshipCard(race: race, rows: r.rows, title: "Championship after the race")
        }
        ForEach(sessions.filter { $0.name != "Race" }) { s in F1SessionCard(session: s) }
        F1CircuitCard(race: race)
    }
}

private struct F1PodiumCard: View {
    let rows: [F1.Row]

    var body: some View {
        if rows.count == 3 {
            let order = [rows[1], rows[0], rows[2]]
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(order) { r in
                    let first = r.position == "1"
                    NavigationLink { F1DriverPage(ref: r.driver) } label: {
                        VStack(spacing: 5) {
                            F1Avatar(wiki: r.driver.wiki, teamId: r.driver.teamId, team: r.team,
                                     nationality: r.driver.nationality, size: first ? 74 : 58)
                            Text(r.driver.short).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                            Text(r.team).font(.caption2).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.7)
                            Text(r.detail).font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                            Text("P\(r.position)").font(.caption.weight(.heavy))
                                .padding(.horizontal, 10).padding(.vertical, 3)
                                .background(Capsule().fill(first ? Color.yellow.opacity(0.85) : Color.white.opacity(0.18)))
                                .foregroundStyle(first ? Color.black : Color.white)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(hex: F1.color(teamId: r.driver.teamId, name: r.team)).opacity(0.22)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct F1FastestLapCard: View {
    let rows: [F1.Row]

    var body: some View {
        if let r = rows.first(where: { $0.fastest }) {
            HStack(spacing: 12) {
                Image(systemName: "stopwatch.fill").font(.title2).foregroundStyle(.purple)
                VStack(alignment: .leading, spacing: 2) {
                    Text("FASTEST LAP").font(.caption2.weight(.bold)).foregroundStyle(Theme.secondary)
                    Text(r.driver.name).font(.subheadline.weight(.semibold))
                    Text(r.team).font(.caption).foregroundStyle(Theme.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(r.fastestLap.isEmpty ? "–" : r.fastestLap).font(.title3.weight(.heavy)).monospacedDigit()
                    if !r.fastestLapNo.isEmpty { Text("Lap \(r.fastestLapNo)").font(.caption).foregroundStyle(Theme.secondary) }
                }
            }
            .card()
        }
    }
}

private struct F1PitStopCard: View {
    let race: F1.Race
    let rows: [F1.Row]

    var body: some View {
        Loader(id: "f1-pits-\(race.id)", load: { () async throws -> [F1.PitStop] in
            let stops = await F1.pitStops(race)
            if stops.isEmpty { throw FetchError.parse("No pit stops") }
            return stops
        }, content: { (stops: [F1.PitStop]) in
            card(stops)
        })
    }

    private func card(_ stops: [F1.PitStop]) -> some View {
        let fastest = stops.filter { $0.seconds < 9000 }.sorted { $0.seconds < $1.seconds }.prefix(5)
        let counts = Dictionary(grouping: stops, by: { $0.driverId }).mapValues { $0.count }
        let most = counts.values.max() ?? 0
        return VStack(alignment: .leading, spacing: 8) {
            CardTitle("Pit stops")
            HStack {
                F1StatTile(value: "\(stops.count)", label: "Stops")
                F1StatTile(value: fastest.first.map { "\($0.duration)s" } ?? "–", label: "Fastest")
                F1StatTile(value: "\(most)", label: "Most by one")
            }
            Divider().overlay(Theme.separator)
            ForEach(Array(fastest.enumerated()), id: \.offset) { i, s in
                let r = rows.first { $0.driver.id == s.driverId }
                HStack(spacing: 10) {
                    Text("\(i + 1)").font(.subheadline.weight(.bold)).monospacedDigit().frame(width: 20, alignment: .leading)
                    Text(r?.driver.short ?? s.driverId).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(r?.team ?? "").font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                    Spacer(minLength: 6)
                    Text("Lap \(s.lap)").font(.caption).foregroundStyle(Theme.secondary)
                    Text("\(s.duration)s").font(.subheadline.weight(.semibold)).monospacedDigit()
                }
            }
        }
        .card()
    }
}

/// Tyre strategy bars. Data: OpenF1 historical stints, matched by car number; hidden without them.
private struct F1TyreCard: View {
    let race: F1.Race
    let rows: [F1.Row]

    var body: some View {
        Loader(id: "f1-tyres-\(race.id)", load: { () async throws -> [String: [F1.Stint]] in
            guard let s = await F1.stints(race) else { throw FetchError.parse("No tyre data") }
            return s
        }, content: { (stints: [String: [F1.Stint]]) in
            card(stints)
        })
    }

    private func card(_ stints: [String: [F1.Stint]]) -> some View {
        let lines = rows.filter { stints[$0.raceNumber] != nil }
        let total = max(1, stints.values.flatMap { $0 }.map { $0.end }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 6) {
            CardTitle("Tyre strategy")
            ForEach(lines) { r in
                HStack(spacing: 8) {
                    Text(r.driver.short).font(.caption.weight(.semibold)).frame(width: 82, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
                    F1StintBar(stints: stints[r.raceNumber] ?? [], total: total)
                }
            }
            HStack(spacing: 12) {
                ForEach(["SOFT", "MEDIUM", "HARD", "INTERMEDIATE", "WET"], id: \.self) { c in
                    HStack(spacing: 4) {
                        Circle().fill(Color(hex: F1.compoundColor(c))).frame(width: 9, height: 9)
                        Text(F1.compoundLetter(c)).font(.caption2.weight(.bold)).foregroundStyle(Theme.secondary)
                    }
                }
                Spacer()
                Text("Source: OpenF1").font(.caption2).foregroundStyle(Theme.tertiary)
            }
            .padding(.top, 4)
        }
        .card()
    }
}

private struct F1StintBar: View {
    let stints: [F1.Stint]
    let total: Int

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(Array(stints.enumerated()), id: \.offset) { _, s in
                    let laps = max(1, s.end - s.start + 1)
                    let width = max(6, geo.size.width * CGFloat(laps) / CGFloat(total) - 2)
                    ZStack {
                        RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color(hex: F1.compoundColor(s.compound)))
                        if width > 18 {
                            Text("\(laps)").font(.system(size: 10, weight: .bold)).foregroundStyle(.black.opacity(0.75))
                        }
                    }
                    .frame(width: width)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 18)
    }
}

// MARK: Lap chart

private struct F1LapPoint: Identifiable {
    let id: Int
    let driver: String
    let lap: Int
    let y: Int
}

private struct F1ChartEntry: Identifiable {
    let id: String
    let name: String
    let hex: String
    let dashed: Bool
}

/// Position of every driver after every lap; loads only when asked (about a dozen small requests).
private struct F1LapChartCard: View {
    let race: F1.Race
    let rows: [F1.Row]
    @State private var chart: F1.LapChart?
    @State private var loading = false
    @State private var failed = false
    @State private var selected: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle("Positions lap by lap")
            if let chart {
                chartView(chart)
            } else if loading {
                HStack { ProgressView(); Text("Loading laps…").font(.subheadline).foregroundStyle(Theme.secondary) }
            } else {
                Button {
                    loading = true
                    failed = false
                    Task {
                        let c = await F1.lapChart(race)
                        chart = c
                        failed = c == nil
                        loading = false
                    }
                } label: {
                    Label("Show lap chart", systemImage: "chart.xyaxis.line").font(.subheadline.weight(.semibold))
                }
                if failed { Text("No lap data for this race.").font(.caption).foregroundStyle(Theme.secondary) }
            }
        }
        .card()
    }

    private var entries: [F1ChartEntry] {
        var seenTeams = Set<String>()
        var out: [F1ChartEntry] = []
        for r in rows {
            let dashed = seenTeams.contains(r.driver.teamId)
            seenTeams.insert(r.driver.teamId)
            out.append(F1ChartEntry(id: r.driver.id, name: r.driver.short, hex: F1.color(teamId: r.driver.teamId, name: r.team), dashed: dashed))
        }
        return out
    }

    private func points(_ chart: F1.LapChart, top: Int) -> [F1LapPoint] {
        var out: [F1LapPoint] = []
        var n = 0
        for e in entries {
            guard let list = chart.positions[e.id] else { continue }
            for (i, p) in list.enumerated() where p > 0 {
                out.append(F1LapPoint(id: n, driver: e.id, lap: i + 1, y: top + 1 - p))
                n += 1
            }
        }
        return out
    }

    @ViewBuilder private func chartView(_ chart: F1.LapChart) -> some View {
        let top = max(chart.positions.count, 2)
        let list = entries.filter { chart.positions[$0.id] != nil }
        let pts = points(chart, top: top)
        let ticks: [Int] = [1, 5, 10, 15, 20].filter { $0 <= top }.map { top + 1 - $0 }
        let byDriver = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        Chart(pts) { p in
            let e = byDriver[p.driver]
            let on = selected == nil || selected == p.driver
            LineMark(x: .value("Lap", p.lap), y: .value("Position", p.y), series: .value("Driver", p.driver))
                .foregroundStyle(Color(hex: e?.hex ?? "8E8E93"))
                .lineStyle(StrokeStyle(lineWidth: selected == p.driver ? 3.2 : 1.6, dash: (e?.dashed ?? false) ? [4, 3] : []))
                .opacity(on ? 1 : 0.12)
        }
        .chartYScale(domain: 1...top)
        .chartYAxis {
            AxisMarks(values: ticks) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let v = value.as(Int.self) { Text("P\(top + 1 - v)").font(.caption2) }
                }
            }
        }
        .frame(height: 260)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(list) { e in
                    Button { selected = selected == e.id ? nil : e.id } label: {
                        HStack(spacing: 4) {
                            Circle().fill(Color(hex: e.hex)).frame(width: 8, height: 8)
                            Text(e.name).font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Capsule().fill(selected == e.id ? Color.white.opacity(0.28) : Color.white.opacity(0.1)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        Text("Tap a driver to highlight. The second driver of each team is dashed.").font(.caption2).foregroundStyle(Theme.tertiary)
    }
}

// MARK: - Race weekend

private struct F1Weekend: View {
    let race: F1.Race

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            F1CountdownCard(race: race)
            if race.schedule.count > 1 { F1ScheduleCard(race: race) }
            Loader(id: "f1-weekend-\(race.id)", poll: { (_: [F1.Session]) in 300 },
                   load: { try await F1.sessions(race) }, content: { (sessions: [F1.Session]) in
                       if sessions.isEmpty {
                           // Something to show, so that this keeps looking for results.
                           Text("Qualifying results appear here once they are published.")
                               .font(.footnote).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
                       }
                       ForEach(sessions) { s in F1SessionCard(session: s) }
                   })
            F1CircuitCard(race: race)
            F1WeekendStandings(race: race)
            Text("Formula 1 has no free live timing. Results of qualifying, the sprint and the race appear here as soon as Jolpica publishes them, and this page refreshes every five minutes while it is open.")
                .font(.caption2).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
        }
    }
}

private enum F1Phase {
    case upcoming, running, finished
}

private func f1Phase(_ item: F1.ScheduleItem, now: Date) -> F1Phase {
    let name = item.name.lowercased()
    let hours: Double = name.contains("race") ? 2 : 1.25
    if now < item.date { return .upcoming }
    if now < item.date.addingTimeInterval(hours * 3600) { return .running }
    return .finished
}

private struct F1CountdownCard: View {
    let race: F1.Race

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 30)) { context in
            let now = context.date
            let next = race.schedule.first { f1Phase($0, now: now) != .finished }
            VStack(spacing: 6) {
                if let next {
                    let running = f1Phase(next, now: now) == .running
                    Text(running ? "NOW" : "NEXT SESSION").font(.caption2.weight(.bold)).foregroundStyle(Theme.secondary)
                    Text(next.name).font(.title2.weight(.heavy))
                    if running {
                        Text("In progress · started \(Fmt.time(next.date))").font(.subheadline.weight(.semibold))
                    } else {
                        Text(next.date, style: .relative).font(.title3.weight(.semibold)).monospacedDigit()
                        Text("\(Fmt.day(next.date)) · \(Fmt.time(next.date))").font(.subheadline).foregroundStyle(Theme.secondary)
                    }
                } else {
                    Text("Race weekend is over").font(.title3.weight(.heavy))
                    Text("The full result appears here once Jolpica has it.").font(.subheadline).foregroundStyle(Theme.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }
}

private struct F1ScheduleCard: View {
    let race: F1.Race

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 60)) { context in
            VStack(alignment: .leading, spacing: 0) {
                CardTitle("Weekend")
                ForEach(Array(race.schedule.enumerated()), id: \.offset) { i, item in
                    if i > 0 { Divider().overlay(Theme.separator) }
                    row(item, phase: f1Phase(item, now: context.date))
                }
            }
            .card()
        }
    }

    private func row(_ item: F1.ScheduleItem, phase: F1Phase) -> some View {
        HStack(spacing: 10) {
            Image(systemName: phase == .finished ? "checkmark.circle.fill" : phase == .running ? "dot.radiowaves.left.and.right" : "circle")
                .foregroundStyle(phase == .finished ? Color.green : phase == .running ? Color.red : Theme.tertiary)
                .frame(width: 22)
            Text(item.name).font(.subheadline.weight(.semibold))
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(Fmt.day(item.date)).font(.caption).foregroundStyle(Theme.secondary)
                Text(Fmt.time(item.date)).font(.subheadline.weight(.semibold)).monospacedDigit()
            }
        }
        .padding(.vertical, 8)
    }
}

/// Top of the championship before the race.
private struct F1WeekendStandings: View {
    let race: F1.Race

    var body: some View {
        Loader(id: "f1-weekend-standings-\(race.id)", load: { () async throws -> [F1.Standing] in
            let d = try await F1.driverStandings()
            return Array(d.prefix(5))
        }, content: { (top: [F1.Standing]) in
            VStack(alignment: .leading, spacing: 8) {
                CardTitle("Championship")
                ForEach(top) { s in
                    if let d = s.driver {
                        NavigationLink { F1DriverPage(ref: d) } label: {
                            HStack(spacing: 10) {
                                Text(s.position).font(.subheadline.weight(.bold)).monospacedDigit().frame(width: 22, alignment: .leading)
                                F1Avatar(wiki: d.wiki, teamId: d.teamId, team: d.team, nationality: d.nationality, size: 30)
                                Text(d.short).font(.subheadline.weight(.semibold))
                                Text(d.team).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                                Spacer(minLength: 6)
                                Text(s.points).font(.subheadline.weight(.semibold)).monospacedDigit()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .card()
        })
    }
}
