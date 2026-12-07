import SwiftUI

/// Biathlon: "Calendar" (World Cup stops and the World Championships; a stop opens its
/// races, a race its results) and "Standings" (overall, discipline and nations cups).
struct BiathlonView: View {
    var refresh = 0
    @AppStorage("biathlonTab") private var tab = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !Biathlon.ibuEnabled {
                // Wikipedia's season article has the calendar, results and standings in one page.
                BiathlonCalendar(refresh: refresh)
            } else {
                Picker("", selection: $tab) {
                    Text("Calendar").tag(0)
                    Text("Standings").tag(1)
                }
                .pickerStyle(.segmented)
            }
            if !Biathlon.ibuEnabled {
                EmptyView()
            } else if tab == 1 { BiathlonStandingsView(refresh: refresh) } else { BiathlonCalendar(refresh: refresh) }
        }
    }
}

private enum BiathlonData {
    case ibu([Biathlon.Event])
    case wiki([WikiSectionTables])
}

private struct BiathlonCalendar: View {
    let refresh: Int

    var body: some View {
        Loader(id: "biathlon-cal-\(refresh)", load: { () async throws -> BiathlonData in
            if let e = try? await Biathlon.events() { return .ibu(e) }
            return .wiki(try await Biathlon.wikiSections())
        }) { data in
            switch data {
            case .ibu(let events):
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(events) { e in
                        NavigationLink { BiathlonEventPage(event: e) } label: { EventRow(event: e) }
                            .buttonStyle(.plain)
                    }
                    Text("Results: IBU (biathlonresults.com)").font(.caption2).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
                }
            case .wiki(let sections):
                WikiFallback(sections: sections)
            }
        }
    }
}

private struct WikiFallback: View {
    let sections: [WikiSectionTables]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(sections) { sec in
                if !sec.tables.isEmpty {
                    Text(sec.title).font(.title3.weight(.bold)).padding(.horizontal, 4)
                    ForEach(Array(sec.tables.enumerated()), id: \.offset) { _, t in WikiTableCard(table: t) }
                }
            }
            Text("From Wikipedia (CC BY-SA). Live results aren’t available: the IBU’s results service doesn’t allow access from apps.").font(.caption2).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
        }
    }
}

private struct EventRow: View {
    let event: Biathlon.Event
    var body: some View {
        HStack(spacing: 12) {
            NationFlag(nat: event.nation, size: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(event.place).font(.headline).lineLimit(1)
                Text(event.isWorlds ? "World Championships" : "World Cup")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(event.isWorlds ? Color(hex: "ffd60a") : Theme.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(dates).font(.subheadline.weight(.semibold)).monospacedDigit()
                if event.isCurrent {
                    Text("NOW").font(.caption2.weight(.heavy)).foregroundStyle(.black)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Color(hex: "30d158"), in: Capsule())
                } else if event.isFinished {
                    Text("Finished").font(.caption2).foregroundStyle(Theme.tertiary)
                }
            }
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.tertiary)
        }
        .card(padding: 14)
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(event.isWorlds ? Color(hex: "ffd60a").opacity(0.6) : .clear, lineWidth: 1.5))
    }

    private var dates: String {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("d MMM")
        return "\(f.string(from: event.start)) – \(f.string(from: event.end))"
    }
}

struct NationFlag: View {
    let nat: String
    var size: CGFloat = 22
    var body: some View {
        CachedImage(url: Biathlon.flag(nat)) { $0.resizable().scaledToFit() } placeholder: {
            Text(nat).font(.system(size: size * 0.36, weight: .bold)).foregroundStyle(Theme.secondary)
        }
        .frame(width: size, height: size)
    }
}

struct BiathlonEventPage: View {
    let event: Biathlon.Event

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    NationFlag(nat: event.nation, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.place).font(.title2.weight(.heavy))
                        Text(event.name).font(.caption).foregroundStyle(Theme.secondary).lineLimit(2)
                    }
                }
                .padding(.horizontal, 4)
                Loader(id: "biathlon-ev-\(event.id)", poll: { (r: [Biathlon.Race]) in r.contains(where: \.isLive) ? 60 : nil },
                       load: { try await Biathlon.races(event) }) { races in
                    VStack(spacing: 10) {
                        ForEach(races) { r in
                            NavigationLink { BiathlonRacePage(race: r, place: event.place) } label: { RaceRow(race: r) }
                                .buttonStyle(.plain)
                                .disabled(!r.hasResults)
                        }
                        if races.isEmpty { MessageCard(text: "No races listed yet.", isError: false) }
                    }
                }
            }
            .padding(16)
        }
        .background(PageBackground(color: "1d3a5c"))
        .navigationTitle(event.place)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct RaceRow: View {
    let race: Biathlon.Race
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: race.isRelay ? "person.3.fill" : "figure.skiing.crosscountry")
                .font(.title3).frame(width: 30).foregroundStyle(Theme.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(race.title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                if let s = race.start {
                    Text("\(Fmt.day(s)) · \(Fmt.time(s))").font(.caption).foregroundStyle(Theme.secondary)
                }
            }
            Spacer(minLength: 8)
            if race.isLive {
                Text("LIVE").font(.caption2.weight(.heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(Color(hex: "ff453a"), in: Capsule())
            } else if race.hasResults {
                Text("Results").font(.caption.weight(.semibold)).foregroundStyle(Theme.secondary)
            }
            if race.hasResults { Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.tertiary) }
        }
        .card(padding: 14)
    }
}

struct BiathlonRacePage: View {
    let race: Biathlon.Race
    let place: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(race.title).font(.title2.weight(.heavy))
                    Text(place).font(.subheadline).foregroundStyle(Theme.secondary)
                }
                .padding(.horizontal, 4)
                Loader(id: "biathlon-race-\(race.id)", poll: { _ in race.isLive ? 30 : nil },
                       load: { try await Biathlon.results(race) }) { rows in
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                            if i > 0 { Divider().overlay(Theme.separator) }
                            ResultRow(r: r)
                        }
                        if rows.isEmpty { Text("No results yet.").foregroundStyle(Theme.secondary).padding() }
                    }
                    .card()
                }
                Text("Shooting: misses in total (prone + standing per bout). Results: IBU.")
                    .font(.caption2).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
            }
            .padding(16)
        }
        .background(PageBackground(color: "1d3a5c"))
        .navigationTitle(race.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ResultRow: View {
    let r: Biathlon.Result
    var body: some View {
        HStack(spacing: 10) {
            Text(r.rank).font(.subheadline.weight(.bold)).monospacedDigit().frame(width: 30, alignment: .leading)
            NationFlag(nat: r.nation, size: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                if let s = r.shooting {
                    HStack(spacing: 4) {
                        Image(systemName: "scope").font(.caption2)
                        Text(s).font(.caption).monospacedDigit()
                    }
                    .foregroundStyle(Theme.secondary)
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                if let t = r.time { Text(t).font(.subheadline.weight(.semibold)).monospacedDigit() }
                if let b = r.behind { Text(b).font(.caption).monospacedDigit().foregroundStyle(Theme.secondary) }
            }
        }
        .padding(.vertical, 9)
    }
}

private struct BiathlonStandingsView: View {
    let refresh: Int
    @AppStorage("biathlonWomen") private var women = false
    @State private var cupId: String?

    var body: some View {
        Loader(id: "biathlon-cups", load: { try await Biathlon.cups() }) { cups in
            let mine = cups.filter { women ? $0.isWomen : $0.isMen }
            let selected = mine.first { $0.id == cupId } ?? mine.first(where: \.isTotal) ?? mine.first
            VStack(alignment: .leading, spacing: 12) {
                Picker("", selection: $women) {
                    Text("Men").tag(false)
                    Text("Women").tag(true)
                }
                .pickerStyle(.segmented)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(mine) { c in
                            Button { cupId = c.id } label: {
                                Text(chip(c.name))
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(c.id == selected?.id ? Color.white : Theme.card2, in: Capsule())
                                    .foregroundStyle(c.id == selected?.id ? Color.black : Color.white)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if let cup = selected {
                    Loader(id: "biathlon-cup-\(cup.id)-\(refresh)", load: { try await Biathlon.standings(cup) }) { rows in
                        VStack(spacing: 0) {
                            ForEach(Array(rows.prefix(60).enumerated()), id: \.offset) { i, r in
                                if i > 0 { Divider().overlay(Theme.separator) }
                                HStack(spacing: 10) {
                                    Text(r.rank).font(.subheadline.weight(.bold)).monospacedDigit().frame(width: 30, alignment: .leading)
                                    NationFlag(nat: r.nation, size: 20)
                                    Text(r.name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                                    Spacer(minLength: 6)
                                    Text(r.points).font(.subheadline.weight(.bold)).monospacedDigit()
                                }
                                .padding(.vertical, 9)
                            }
                            if rows.isEmpty { Text("No standings yet.").foregroundStyle(Theme.secondary).padding() }
                        }
                        .card()
                    }
                }
            }
        }
    }

    /// "Women's Sprint Score" -> "Sprint".
    private func chip(_ name: String) -> String {
        var s = name
        for w in ["Women's ", "Men's ", "Women ", "Men ", " Score", " Cup"] { s = s.replacingOccurrences(of: w, with: "") }
        if s.lowercased() == "total" { return "Overall" }
        return s.isEmpty ? name : s
    }
}
