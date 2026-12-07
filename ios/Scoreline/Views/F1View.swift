import SwiftUI

/// Formula 1: calendar (a race opens its results), driver and constructor standings.
struct F1View: View {
    var refresh = 0
    @AppStorage("f1Tab") private var tab = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("", selection: $tab) {
                Text("Races").tag(0)
                Text("Drivers").tag(1)
                Text("Teams").tag(2)
            }
            .pickerStyle(.segmented)
            switch tab {
            case 1: F1StandingsList(teams: false, refresh: refresh)
            case 2: F1StandingsList(teams: true, refresh: refresh)
            default: F1Calendar(refresh: refresh)
            }
            Text("Data: Jolpica (Ergast-compatible F1 API).").font(.caption2).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
        }
    }
}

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

private struct F1StandingsList: View {
    let teams: Bool
    let refresh: Int

    var body: some View {
        Loader(id: "f1-standings-\(teams)-\(refresh)",
               load: { () async throws -> [F1.Standing] in
                   if teams { return try await F1.constructorStandings() }
                   return try await F1.driverStandings()
               }) { rows in
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, s in
                    if i > 0 { Divider().overlay(Theme.separator) }
                    HStack(spacing: 10) {
                        Text(s.position).font(.subheadline.weight(.bold)).monospacedDigit().frame(width: 28, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                            if !s.team.isEmpty { Text(s.team).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1) }
                        }
                        Spacer(minLength: 6)
                        if s.wins != "0" && !s.wins.isEmpty {
                            Text("\(s.wins) W").font(.caption).foregroundStyle(Theme.secondary)
                        }
                        Text(s.points).font(.subheadline.weight(.bold)).monospacedDigit().frame(minWidth: 40, alignment: .trailing)
                    }
                    .padding(.vertical, 9)
                }
                if rows.isEmpty { Text("No standings yet.").foregroundStyle(Theme.secondary).padding() }
            }
            .card()
        }
    }
}

struct F1RacePage: View {
    let race: F1.Race

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(race.name).font(.system(size: 26, weight: .heavy))
                    Text("\(race.circuit) · \(race.place)").font(.subheadline).foregroundStyle(Theme.secondary)
                    Text(Fmt.day(race.date)).font(.subheadline.weight(.semibold))
                }
                .padding(.top, 8)
                Loader(id: "f1-race-\(race.id)", load: { try await F1.sessions(race) }) { sessions in
                    if sessions.isEmpty {
                        MessageCard(text: "No results yet.", isError: false)
                    } else {
                        ForEach(sessions) { s in
                            VStack(alignment: .leading, spacing: 0) {
                                CardTitle(s.name).padding(.bottom, 6)
                                ForEach(Array(s.rows.enumerated()), id: \.offset) { i, r in
                                    if i > 0 { Divider().overlay(Theme.separator) }
                                    HStack(spacing: 10) {
                                        Text(r.position).font(.subheadline.weight(.bold)).monospacedDigit().frame(width: 28, alignment: .leading)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(r.driver).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                                            Text(r.team).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                                        }
                                        Spacer(minLength: 6)
                                        Text(r.detail).font(.footnote.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                                    }
                                    .padding(.vertical, 8)
                                }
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
        .background(PageBackground())
        .navigationTitle(race.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}
