import SwiftUI

/// Formula 1, in the style of Apple Sports: a status card (next race, or the last result in the
/// off-season), the season rankings (drivers and teams, every row opens a page) and the calendar.
struct F1View: View {
    var refresh = 0
    @AppStorage("f1Page") private var page = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            F1StatusCard(refresh: refresh)
            Picker("", selection: $page) {
                Text("Rankings").tag(0)
                Text("Races").tag(1)
            }
            .pickerStyle(.segmented)
            if page == 1 { F1Calendar(refresh: refresh) } else { F1Rankings(refresh: refresh) }
            Text("Data: Jolpica (Ergast-compatible F1 API); photos and logos from Wikipedia. No live timing: sessions appear once Jolpica has the results.")
                .font(.caption2).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
        }
    }
}

// MARK: - Pieces

/// Driver photo in a team-coloured circle with the nationality flag.
struct F1Avatar: View {
    let wiki: String
    let teamId: String
    let team: String
    var nationality = ""
    var size: CGFloat = 46
    @State private var photo: URL?

    var body: some View {
        let tint = Color(hex: F1.color(teamId: teamId, name: team))
        let flag = F1.flag(nationality)
        ZStack(alignment: .bottomTrailing) {
            Circle().fill(tint.opacity(0.9))
                .overlay {
                    CachedImage(url: photo) {
                        $0.resizable().scaledToFill().frame(width: size, height: size, alignment: .top).clipped()
                    } placeholder: {
                        Image(systemName: "person.fill").font(.system(size: size * 0.42)).foregroundStyle(.white.opacity(0.6))
                    }
                }
                .clipShape(Circle())
                .frame(width: size, height: size)
            if !flag.isEmpty {
                Text(flag).font(.system(size: size * 0.3))
                    .frame(width: size * 0.4, height: size * 0.4)
                    .background(Circle().fill(Color.black.opacity(0.55)))
                    .clipShape(Circle())
                    .offset(x: size * 0.06, y: size * 0.04)
            }
        }
        .frame(width: size, height: size)
        .task(id: wiki) { photo = await F1.photo(wiki: wiki) }
    }
}

/// Team logo on a soft tile; the team colour with the team's initials until the logo is found.
struct F1TeamLogo: View {
    let teamId: String
    let name: String
    let wiki: String
    var size: CGFloat = 46
    @State private var logo: URL?

    var body: some View {
        ZStack {
            Circle().fill(Color(hex: F1.color(teamId: teamId, name: name)).opacity(0.9))
            if let logo {
                LogoView(url: logo, fallback: "", size: size * 0.7)
                    .padding(size * 0.1)
                    .background(Circle().fill(Color.white.opacity(0.92)).frame(width: size * 0.9, height: size * 0.9))
            } else {
                Text(String(name.prefix(3)).uppercased()).font(.system(size: size * 0.28, weight: .heavy)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .task(id: teamId) { logo = await F1.logo(teamId: teamId, wiki: wiki) }
    }
}

private struct F1Stat: View {
    let value: String
    let label: String
    var body: some View {
        VStack(spacing: 3) {
            Text(value).font(.title2.weight(.heavy)).monospacedDigit()
            Text(label.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Status card

private struct F1StatusCard: View {
    let refresh: Int

    private struct Info {
        let races: [F1.Race]
        let podium: [F1.Row]
        let nextSeason: F1.Race?
    }

    var body: some View {
        Loader(id: "f1-status-\(refresh)", poll: { (i: Info) in i.races.contains { $0.isLive } ? 120 : nil },
               load: { () async throws -> Info in
                   let races = try await F1.races()
                   let last = races.last(where: \.isFinished)
                   var podium: [F1.Row] = []
                   if let last { podium = await F1.podium(last) }
                   var nextSeason: F1.Race?
                   if !races.contains(where: { !$0.isFinished }), let y = Int(races.first?.season ?? "") {
                       nextSeason = await F1.firstRace(ofSeason: y + 1)
                   }
                   return Info(races: races, podium: podium, nextSeason: nextSeason)
               }) { info in
            content(info)
        }
    }

    @ViewBuilder private func content(_ info: Info) -> some View {
        let live = info.races.first { $0.isLive }
        let next = info.races.first { !$0.isFinished }
        let last = info.races.last(where: \.isFinished)
        VStack(spacing: 0) {
            Text(live != nil ? "Race weekend" : next != nil ? "Next Race" : "Off Season")
                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
            Divider().overlay(Theme.separator)
            if let race = live ?? next {
                NavigationLink { F1RacePage(race: race) } label: { raceBlock(race, live: live != nil) }.buttonStyle(.plain)
            } else {
                offSeason(info)
            }
            if let last, !info.podium.isEmpty, live == nil {
                Divider().overlay(Theme.separator)
                NavigationLink { F1RacePage(race: last) } label: { podiumBlock(last, info.podium) }.buttonStyle(.plain)
            }
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func raceBlock(_ race: F1.Race, live: Bool) -> some View {
        VStack(spacing: 6) {
            Text(race.name).font(.title3.weight(.heavy)).multilineTextAlignment(.center)
            Text("\(race.circuit) · \(race.place)").font(.subheadline).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            Text(live ? "Results appear when Jolpica has them" : "\(Fmt.day(race.date)) · \(Fmt.time(race.date))")
                .font(.subheadline.weight(.semibold))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18).padding(.horizontal, 14)
        .contentShape(Rectangle())
    }

    private func offSeason(_ info: Info) -> some View {
        VStack(spacing: 6) {
            Text("Off Season").font(.title2.weight(.heavy))
            if let n = info.nextSeason {
                NavigationLink { F1RacePage(race: n) } label: {
                    Text("Formula 1 returns in \(Self.month(n.date)) for the \(n.season) season with the \(n.name).")
                        .font(.subheadline).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                }
                .buttonStyle(.plain)
            } else if let y = Int(info.races.first?.season ?? "") {
                Text("Formula 1 returns for the \(y + 1) season.").font(.subheadline).foregroundStyle(Theme.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22).padding(.horizontal, 14)
    }

    private static func month(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "LLLL"
        return f.string(from: d)
    }

    private func podiumBlock(_ race: F1.Race, _ podium: [F1.Row]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Last race").font(.caption.weight(.bold)).foregroundStyle(Theme.secondary)
                Spacer()
                Text(race.name).font(.caption.weight(.semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            ForEach(podium) { r in
                HStack(spacing: 10) {
                    Text(r.position).font(.subheadline.weight(.bold)).frame(width: 20, alignment: .leading)
                    F1Avatar(wiki: r.driver.wiki, teamId: r.driver.teamId, team: r.team, nationality: r.driver.nationality, size: 34)
                    Text(r.driver.short).font(.subheadline.weight(.semibold))
                    Text(r.team).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(r.detail).font(.footnote.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        }
        .padding(14)
        .contentShape(Rectangle())
    }
}

// MARK: - Rankings

private struct F1Rankings: View {
    let refresh: Int
    @AppStorage("f1Teams") private var teams = false

    var body: some View {
        Loader(id: "f1-rankings-\(refresh)", load: { try await F1.rankings() }) { r in
            VStack(spacing: 0) {
                Text("\(r.season) Rankings").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                Picker("", selection: $teams) {
                    Text("Drivers").tag(false)
                    Text("Teams").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12).padding(.bottom, 10)
                HStack {
                    Text(teams ? "Team" : "Driver").frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 78)
                    Text("W").frame(width: 38)
                    Text("Pts").frame(width: 52, alignment: .trailing)
                }
                .font(.subheadline).foregroundStyle(Theme.secondary)
                .padding(.horizontal, 14).padding(.bottom, 4)
                let rows = teams ? r.teams : r.drivers
                if rows.isEmpty {
                    Text("No standings yet.").foregroundStyle(Theme.secondary).padding(20)
                }
                ForEach(rows) { s in
                    NavigationLink {
                        if teams, let t = s.teamRef { F1TeamPage(ref: t) } else if let d = s.driver { F1DriverPage(ref: d) }
                    } label: { row(s) }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 6)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }

    private func row(_ s: F1.Standing) -> some View {
        HStack(spacing: 10) {
            Text(s.position).font(.title3.weight(.semibold)).monospacedDigit().frame(width: 28, alignment: .center)
            if teams, let t = s.teamRef {
                F1TeamLogo(teamId: t.id, name: t.name, wiki: t.wiki, size: 46)
            } else if let d = s.driver {
                F1Avatar(wiki: d.wiki, teamId: d.teamId, team: d.team, nationality: d.nationality, size: 46)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(teams ? s.name : (s.driver?.short ?? s.name)).font(.title3.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
                if !teams { Text(s.team).font(.subheadline).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8) }
            }
            Spacer(minLength: 4)
            Text(s.wins).font(.title3).monospacedDigit().frame(width: 38)
            Text(s.points).font(.title3).monospacedDigit().frame(width: 52, alignment: .trailing)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}

// MARK: - Calendar

private struct F1Calendar: View {
    let refresh: Int

    var body: some View {
        Loader(id: "f1-races-\(refresh)", load: { try await F1.races() }) { races in
            VStack(spacing: 10) {
                ForEach(races) { r in
                    NavigationLink { F1RacePage(race: r) } label: { row(r) }.buttonStyle(.plain)
                }
            }
        }
    }

    private func row(_ r: F1.Race) -> some View {
        HStack(spacing: 12) {
            Text(r.round).font(.headline.weight(.heavy)).monospacedDigit().frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(r.name).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                Text(r.place).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(Fmt.day(r.date)).font(.subheadline.weight(.semibold))
                if r.isFinished { Text("Finished").font(.caption2).foregroundStyle(Theme.tertiary) }
            }
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.tertiary)
        }
        .card(padding: 14)
    }
}

// MARK: - Race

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
                if !race.isFinished && race.schedule.count > 1 { scheduleCard }
                Loader(id: "f1-race-\(race.id)", poll: { (_: [F1.Session]) in race.isFinished ? nil : 300 },
                       load: { try await F1.sessions(race) }) { sessions in
                    if sessions.isEmpty {
                        MessageCard(text: race.isFinished ? "No results available." : "No results yet.", isError: false)
                    } else {
                        ForEach(sessions) { s in sessionCard(s) }
                    }
                }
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

    private var scheduleCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardTitle("Weekend")
            ForEach(Array(race.schedule.enumerated()), id: \.offset) { i, item in
                if i > 0 { Divider().overlay(Theme.separator) }
                HStack {
                    Text(item.name).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(Fmt.day(item.date)) · \(Fmt.time(item.date))").font(.subheadline).foregroundStyle(Theme.secondary).monospacedDigit()
                }
                .padding(.vertical, 8)
            }
        }
        .card()
    }

    private func sessionCard(_ s: F1.Session) -> some View {
        let isRace = s.name == "Race" || s.name == "Sprint"
        return VStack(alignment: .leading, spacing: 0) {
            CardTitle(s.name).padding(.bottom, 6)
            ForEach(Array(s.rows.enumerated()), id: \.offset) { i, r in
                if i > 0 { Divider().overlay(Theme.separator) }
                NavigationLink { F1DriverPage(ref: r.driver) } label: { row(r, isRace: isRace) }.buttonStyle(.plain)
            }
        }
        .card()
    }

    private func row(_ r: F1.Row, isRace: Bool) -> some View {
        HStack(spacing: 10) {
            Text(r.position).font(.subheadline.weight(.bold)).monospacedDigit().frame(width: 26, alignment: .leading)
            F1Avatar(wiki: r.driver.wiki, teamId: r.driver.teamId, team: r.team, nationality: r.driver.nationality, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(r.driver.name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    if r.fastest { Image(systemName: "stopwatch.fill").font(.caption2).foregroundStyle(.purple) }
                }
                Text(isRace && !r.grid.isEmpty ? "\(r.team) · grid \(r.grid)" : r.team)
                    .font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                Text(r.detail).font(.footnote.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                if isRace, let p = Double(r.points), p > 0 {
                    Text("+\(r.points) pts").font(.caption2).foregroundStyle(Theme.secondary)
                }
            }
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }
}

// MARK: - Driver

struct F1DriverPage: View {
    let ref: F1.DriverRef

    var body: some View {
        let hex = F1.color(teamId: ref.teamId, name: ref.team)
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 8) {
                    F1Avatar(wiki: ref.wiki, teamId: ref.teamId, team: ref.team, nationality: ref.nationality, size: 104)
                    Text(ref.name).font(.title2.weight(.heavy)).multilineTextAlignment(.center)
                    Text([ref.number.isEmpty ? "" : "#\(ref.number)", ref.team].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.white.opacity(0.75))
                }
                .frame(maxWidth: .infinity).padding(.vertical, 18)
                Loader(id: "f1-driver-\(ref.id)", load: { try await F1.driverProfile(ref) }) { p in
                    VStack(spacing: 14) {
                        if let s = p.standing {
                            HStack {
                                F1Stat(value: s.position, label: "Position")
                                F1Stat(value: s.points, label: "Points")
                                F1Stat(value: s.wins, label: "Wins")
                            }
                            .card()
                        }
                        if !p.results.isEmpty { results(p.results) }
                        if !p.seasons.isEmpty { career(p.seasons) }
                        if let about = p.about, !about.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                CardTitle("About")
                                Text(about).font(.subheadline)
                            }
                            .card()
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(PageBackground(color: hex))
        .environment(\.pageColor, hex)
        .navigationTitle(ref.short)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func results(_ lines: [F1.RaceLine]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            CardTitle("Results \(lines.first?.race.season ?? "")")
            ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                if i > 0 { Divider().overlay(Theme.separator) }
                NavigationLink { F1RacePage(race: l.race) } label: {
                    HStack(spacing: 10) {
                        Text(l.race.round).font(.caption.weight(.bold)).foregroundStyle(Theme.secondary).frame(width: 22, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.race.name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                            Text(l.grid.isEmpty ? l.status : "Grid \(l.grid) · \(l.status)")
                                .font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        if l.fastest { Image(systemName: "stopwatch.fill").font(.caption2).foregroundStyle(.purple) }
                        Text(Int(l.position) != nil ? "P\(l.position)" : l.position).font(.headline.weight(.heavy)).monospacedDigit()
                        Text(l.points).font(.subheadline).foregroundStyle(Theme.secondary).monospacedDigit().frame(width: 30, alignment: .trailing)
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .card()
    }

    private func career(_ seasons: [F1.SeasonLine]) -> some View {
        let titles = seasons.filter { $0.position == "1" }.count
        let wins = seasons.compactMap { Int($0.wins) }.reduce(0, +)
        return VStack(alignment: .leading, spacing: 0) {
            CardTitle("Career")
            HStack {
                F1Stat(value: "\(seasons.count)", label: "Seasons")
                F1Stat(value: "\(wins)", label: "Wins")
                F1Stat(value: "\(titles)", label: "Titles")
            }
            .padding(.bottom, 8)
            ForEach(Array(seasons.enumerated()), id: \.offset) { i, s in
                Divider().overlay(Theme.separator)
                HStack(spacing: 10) {
                    Text(s.season).font(.subheadline.weight(.bold)).monospacedDigit().frame(width: 44, alignment: .leading)
                    Text(s.team).font(.subheadline).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength: 6)
                    Text("P\(s.position)").font(.subheadline.weight(.semibold)).monospacedDigit()
                    Text("\(s.points) pts").font(.caption).foregroundStyle(Theme.secondary).monospacedDigit().frame(width: 62, alignment: .trailing)
                }
                .padding(.vertical, 7)
            }
        }
        .card()
    }
}

// MARK: - Team

struct F1TeamPage: View {
    let ref: F1.TeamRef

    var body: some View {
        let hex = F1.color(teamId: ref.id, name: ref.name)
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 8) {
                    F1TeamLogo(teamId: ref.id, name: ref.name, wiki: ref.wiki, size: 96)
                    Text(ref.name).font(.title2.weight(.heavy)).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 18)
                Loader(id: "f1-team-\(ref.id)", load: { try await F1.teamProfile(ref) }) { p in
                    VStack(spacing: 14) {
                        if let s = p.standing {
                            HStack {
                                F1Stat(value: s.position, label: "Position")
                                F1Stat(value: s.points, label: "Points")
                                F1Stat(value: s.wins, label: "Wins")
                            }
                            .card()
                        }
                        if !p.drivers.isEmpty { drivers(p.drivers) }
                        if !p.results.isEmpty { results(p.results) }
                        if !p.seasons.isEmpty { history(p.seasons) }
                        if let about = p.about, !about.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                CardTitle("About")
                                Text(about).font(.subheadline)
                            }
                            .card()
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(PageBackground(color: hex))
        .environment(\.pageColor, hex)
        .navigationTitle(ref.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func drivers(_ list: [F1.Standing]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            CardTitle("Drivers")
            ForEach(Array(list.enumerated()), id: \.offset) { i, s in
                if i > 0 { Divider().overlay(Theme.separator) }
                if let d = s.driver {
                    NavigationLink { F1DriverPage(ref: d) } label: {
                        HStack(spacing: 10) {
                            F1Avatar(wiki: d.wiki, teamId: d.teamId, team: d.team, nationality: d.nationality, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(d.name).font(.subheadline.weight(.semibold))
                                Text("P\(s.position) · \(s.wins) wins").font(.caption).foregroundStyle(Theme.secondary)
                            }
                            Spacer(minLength: 6)
                            Text("\(s.points) pts").font(.subheadline.weight(.bold)).monospacedDigit()
                        }
                        .padding(.vertical, 7)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card()
    }

    private func results(_ lines: [F1.TeamRaceLine]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            CardTitle("Results \(lines.first?.race.season ?? "")")
            ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                if i > 0 { Divider().overlay(Theme.separator) }
                NavigationLink { F1RacePage(race: l.race) } label: {
                    HStack(spacing: 10) {
                        Text(l.race.round).font(.caption.weight(.bold)).foregroundStyle(Theme.secondary).frame(width: 22, alignment: .leading)
                        Text(l.race.name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 6)
                        ForEach(l.entries) { e in
                            VStack(spacing: 1) {
                                Text(Int(e.position) != nil ? "P\(e.position)" : e.position).font(.subheadline.weight(.bold)).monospacedDigit()
                                Text(e.driver.short.components(separatedBy: " ").last ?? "").font(.system(size: 9)).foregroundStyle(Theme.secondary).lineLimit(1)
                            }
                            .frame(width: 52)
                        }
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .card()
    }

    private func history(_ seasons: [F1.SeasonLine]) -> some View {
        let titles = seasons.filter { $0.position == "1" }.count
        let wins = seasons.compactMap { Int($0.wins) }.reduce(0, +)
        return VStack(alignment: .leading, spacing: 0) {
            CardTitle("History")
            HStack {
                F1Stat(value: "\(seasons.count)", label: "Seasons")
                F1Stat(value: "\(wins)", label: "Wins")
                F1Stat(value: "\(titles)", label: "Titles")
            }
            .padding(.bottom, 8)
            ForEach(Array(seasons.prefix(15).enumerated()), id: \.offset) { _, s in
                Divider().overlay(Theme.separator)
                HStack(spacing: 10) {
                    Text(s.season).font(.subheadline.weight(.bold)).monospacedDigit().frame(width: 44, alignment: .leading)
                    Spacer(minLength: 6)
                    Text("P\(s.position)").font(.subheadline.weight(.semibold)).monospacedDigit()
                    Text("\(s.points) pts").font(.caption).foregroundStyle(Theme.secondary).monospacedDigit().frame(width: 62, alignment: .trailing)
                }
                .padding(.vertical, 7)
            }
        }
        .card()
    }
}
