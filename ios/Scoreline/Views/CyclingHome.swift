import SwiftUI

/// Cycling: the race card on top, then Season (profile and calendar), Teams and Rankings.
struct CyclingView: View {
    var refresh = 0
    @AppStorage("cyclingTabV2") private var tab = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            RainbowBar().padding(.top, -6)
            Loader(id: "cycling-hub-\(refresh)",
                   poll: { (h: CyclingHub) in h.liveTour != nil ? 600 : 1800 },
                   load: { try await CyclingHub.load() }) { hub in
                if let e = hub.liveTour { TourPoster(edition: e) } else { RaceHero(hub: hub) }
            }
            Picker("", selection: $tab) {
                Text("Season").tag(0)
                Text("Teams").tag(2)
                Text("Rankings").tag(1)
            }
            .pickerStyle(.segmented)
            if tab == 1 {
                CyclingRankingsView(refresh: refresh)
            } else if tab == 2 {
                CyclingTeamsView(refresh: refresh)
            } else {
                CyclingSeasonView(refresh: refresh)
            }
        }
    }
}

// MARK: - Top card

/// Latest race with its podium, this week's races and the next ones, in the race's colour.
private struct RaceHero: View {
    let hub: CyclingHub
    @State private var tab = 0
    @State private var tint: String?

    var body: some View {
        let race: WTRace? = tab == 0 ? hub.latest : tab == 1 ? hub.week.first : hub.upcoming.first
        let hex = race.flatMap { RaceColors.page($0.name) } ?? tint ?? "2a5a9a"
        VStack(spacing: 14) {
            VStack(spacing: 10) {
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { i in
                        Button { withAnimation(.snappy) { tab = i } } label: {
                            Text(["Latest", "This week", "Upcoming"][i])
                                .font(.subheadline.weight(tab == i ? .bold : .medium))
                                .foregroundStyle(tab == i ? Color.white : Color.white.opacity(0.5))
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Divider().overlay(Theme.separator)
            }
            switch tab {
            case 0: latest
            case 1: list(hub.week, empty: "No WorldTour race this week.")
            default: list(hub.upcoming, empty: "The next races aren’t in the calendar yet.")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.card)
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: hex).opacity(0.85), Color(hex: hex).opacity(0.05)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .task(id: race?.id) {
            tint = nil
            guard let race, RaceColors.page(race.name) == nil, let url = await RaceLogos.logo(race) else { return }
            tint = await LogoTint.hex(url)
        }
    }

    @ViewBuilder private var latest: some View {
        if let race = hub.latest {
            NavigationLink(value: Route.cyclingRace(race)) {
                HStack(spacing: 12) {
                    RaceLogo(race: race, size: 50, round: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(race.name).font(.title3.weight(.heavy)).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(Fmt.text(race.dates)).font(.footnote).foregroundStyle(.white.opacity(0.7))
                    }
                    Spacer(minLength: 4)
                    if race.isMonument { RaceTag(text: "MONUMENT") }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Loader(id: "podium-\(race.id)", load: { try await CyclingHub.podium(race) }) { places in
                if places.count == 3 {
                    PodiumView(places: places)
                } else if let w = race.winner {
                    WinnerLine(name: w)
                }
            }
        } else {
            Text("No results yet.").font(.subheadline).foregroundStyle(Theme.secondary)
        }
    }

    @ViewBuilder private func list(_ races: [WTRace], empty: String) -> some View {
        if races.isEmpty {
            Text(empty).font(.subheadline).foregroundStyle(Theme.secondary).padding(.vertical, 20)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(races.enumerated()), id: \.element.id) { i, r in
                    if i > 0 { Divider().overlay(Theme.separator) }
                    NavigationLink(value: Route.cyclingRace(r)) {
                        HStack(spacing: 12) {
                            RaceLogo(race: r, size: 42, round: true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.name).font(.subheadline.weight(.bold)).multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(Fmt.text(r.dates)).font(.caption).foregroundStyle(.white.opacity(0.7))
                            }
                            Spacer(minLength: 4)
                            if r.isLive && r.winner == nil {
                                RacingTag()
                            } else if let w = r.winner {
                                WinnerLabel(name: w)
                            } else if let s = r.start, s > Date() {
                                Text(Self.days(to: s)).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.7)).fixedSize()
                            }
                        }
                        .padding(.vertical, 9)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private static func days(to d: Date) -> String {
        let cal = Calendar.current
        let n = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: d)).day ?? 0
        return n <= 1 ? "Tomorrow" : "in \(n) days"
    }
}

private struct WinnerLine: View {
    let name: String
    var body: some View {
        NavigationLink(value: Route.rider(name: name)) {
            HStack(spacing: 10) {
                RiderAvatar(name: name, size: 44, ring: Color(hex: "ffd34d"))
                Text(name).font(.headline)
                Spacer()
            }
        }
        .buttonStyle(.plain)
    }
}

/// Bright card colours of the Grand Tours.
private struct TourSkin {
    let top: String
    let bottom: String
    let ink: Color

    init(_ race: String) {
        let n = race.lowercased()
        if n.contains("giro") {
            top = "f4a6c1"; bottom = "d9688f"; ink = Color(hex: "33101d")
        } else if n.contains("vuelta") {
            top = "e23b3b"; bottom = "a81c26"; ink = .white
        } else {
            top = "ffd60a"; bottom = "d99a00"; ink = Color(hex: "241a00")
        }
    }
}

/// During a Grand Tour: today's stage, all stages as bars, the leader and the last winner.
private struct TourPoster: View {
    let edition: Edition

    var body: some View {
        let skin = TourSkin(edition.def.name)
        let today = edition.stages.first { $0.date.map { Calendar.current.isDateInToday($0) } ?? false }
        let next = today ?? edition.stages.first { !$0.isRaced }
        NavigationLink(value: Route.cyclingRace(race)) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    RacingTag(text: today == nil ? "RACING" : "RACING TODAY")
                    Spacer()
                    if let next {
                        Text("Stage \(next.n) of \(edition.stages.count)").font(.footnote.weight(.bold)).foregroundStyle(skin.ink.opacity(0.75))
                    }
                }
                Text(edition.def.name).font(.system(size: 30, weight: .black)).foregroundStyle(skin.ink)
                    .lineLimit(1).minimumScaleFactor(0.7)
                if let next { stage(next, isToday: today != nil) }
                StageBars(stages: edition.stages, selected: next?.n, height: 44, raced: edition.lastRaced?.n ?? 0, onSelect: nil)
                HStack(alignment: .center, spacing: 10) {
                    if let leader = edition.leader(.gc) {
                        let j = edition.def.jersey(.gc)
                        JerseyBadge(color: j.color, size: 26)
                        names(j.label, leader)
                    }
                    if let last = edition.lastRaced, let w = last.winner {
                        RiderAvatar(name: w, size: 34)
                        names("Won stage \(last.n)", w)
                    }
                }
            }
            .padding(16)
            .background(LinearGradient(stops: [.init(color: Color(hex: skin.top), location: 0), .init(color: Color(hex: skin.bottom), location: 0.45),
                                               .init(color: Color.deep(skin.bottom, 0.3), location: 1)],
                                       startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var race: WTRace {
        let dates = edition.stages.compactMap(\.date)
        return WTRace(name: edition.def.wiki, year: edition.year, dates: edition.dates ?? "", start: dates.min(), end: dates.max(), winner: nil, country: nil)
    }

    private func stage(_ s: CyclingStage, isToday: Bool) -> some View {
        let parts: [String?] = [isToday ? "Today" : s.date.map { Fmt.date($0) } ?? "Next", s.kind.label, s.km.map { "\(Int($0.rounded())) km" }]
        return VStack(alignment: .leading, spacing: 3) {
            Text(parts.compactMap { $0 }.joined(separator: " · ").uppercased())
                .font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.7))
            Text(s.route).font(.headline.weight(.heavy)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            TerrainView(kind: s.kind).frame(height: 48).padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 12).padding(.horizontal, 14)
        .background(Color.black.opacity(0.62))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func names(_ label: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption2).foregroundStyle(.white.opacity(0.75))
            Text(name).font(.footnote.weight(.bold)).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Season

/// The season as a mountain profile, then every race along the road.
struct CyclingSeasonView: View {
    var refresh = 0
    @State private var year = Calendar.current.component(.year, from: Date())
    @Environment(\.scrollPageTo) private var scrollTo

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Loader(id: "wt-\(year)-\(refresh)", load: { try await WorldTour.calendar(year) }) { races in
                VStack(alignment: .leading, spacing: 14) {
                    SeasonProfile(races: races, year: $year) { scrollTo("race-\($0.id)") }
                    if races.isEmpty {
                        MessageCard(text: "The \(String(year)) WorldTour calendar isn’t available yet.")
                    } else {
                        road(races)
                    }
                }
            }
            Text("Results from Wikipedia (CC BY-SA).").font(.caption2).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
        }
    }

    private func road(_ races: [WTRace]) -> some View {
        let next = races.first { ($0.start ?? .distantPast) > Date() }?.id
        return VStack(spacing: 10) {
            ForEach(races) { r in
                RoadRow(race: r, isNext: r.id == next).id("race-\(r.id)")
            }
        }
        .background(alignment: .leading) {
            Capsule().fill(Color.white.opacity(0.18)).frame(width: 4).padding(.leading, 20).padding(.vertical, 20)
        }
    }
}

private struct RoadRow: View {
    let race: WTRace
    let isNext: Bool

    var body: some View {
        NavigationLink(value: Route.cyclingRace(race)) {
            HStack(spacing: 12) {
                RaceLogo(race: race, size: 44, round: true)
                    .background(Color(hex: "0a1f3f"), in: Circle())
                if race.isGrandTour { tourCard } else { card }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var card: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Fmt.text(race.dates)).font(.caption).foregroundStyle(Theme.secondary)
                Text(race.name).font(.subheadline.weight(.bold)).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if race.isMonument { RaceTag(text: "MONUMENT").padding(.top, 3) }
            }
            Spacer(minLength: 4)
            trailing(.white)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: 58)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var tourCard: some View {
        let skin = TourSkin(race.name)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Fmt.text(race.dates)).font(.caption.weight(.medium)).foregroundStyle(skin.ink.opacity(0.75))
                Text(race.name).font(.headline.weight(.black)).foregroundStyle(skin.ink).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            trailing(skin.ink)
        }
        .padding(.horizontal, 14).padding(.vertical, 16)
        .frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [Color(hex: skin.top), Color(hex: skin.bottom)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    @ViewBuilder private func trailing(_ ink: Color) -> some View {
        if let w = race.winner {
            WinnerLabel(name: w, color: ink)
        } else if race.isLive {
            RacingTag()
        } else if isNext {
            Text("Next race").font(.caption.weight(.semibold)).foregroundStyle(ink.opacity(0.7)).fixedSize()
        }
    }
}

/// The season drawn as a stage profile: the Grand Tours are the high passes. Tapping a month
/// or a peak moves the calendar there.
private struct SeasonProfile: View {
    let races: [WTRace]
    @Binding var year: Int
    let onSelect: (WTRace) -> Void

    /// x: months from January (0) to the end of October (10); y: height.
    private static let line: [(Double, Double)] = [
        (0, 0.10), (0.45, 0.24), (0.95, 0.16), (1.55, 0.36), (2.05, 0.24), (2.6, 0.54), (3.0, 0.40), (3.45, 0.62), (3.85, 0.42),
        (4.5, 0.86), (5.1, 0.38), (5.7, 0.46), (6.5, 1.0), (7.2, 0.42), (8.2, 0.80), (8.85, 0.38), (9.4, 0.66), (10, 0.14),
    ]
    private struct Peak: Identifiable {
        var id: String { tour }
        let tour: String
        let label: String
        let x: Double
        let y: Double
        let color: String
    }
    private static let peaks: [Peak] = [
        Peak(tour: "giro", label: "Giro", x: 4.5, y: 0.86, color: "f4a6c1"),
        Peak(tour: "tour de france", label: "Tour", x: 6.5, y: 1, color: "ffd60a"),
        Peak(tour: "vuelta", label: "Vuelta", x: 8.2, y: 0.8, color: "ef4444"),
    ]

    var body: some View {
        let points = Self.line.map { CGPoint(x: $0.0 / 10, y: $0.1) }
        let rainbow = LinearGradient(colors: ["0072bc", "e4002b", "ffc72c", "00953b"].map { Color(hex: $0) }, startPoint: .leading, endPoint: .trailing)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Season").font(.headline)
                Spacer()
                yearMenu
            }
            GeometryReader { g in
                let plot = CGRect(x: 0, y: 30, width: g.size.width, height: g.size.height - 30)
                ZStack(alignment: .topLeading) {
                    OutlineShape(points: points, closed: true).fill(rainbow).opacity(0.28)
                        .frame(width: plot.width, height: plot.height).offset(y: plot.minY)
                    OutlineShape(points: points).stroke(rainbow, style: StrokeStyle(lineWidth: 3, lineJoin: .round))
                        .frame(width: plot.width, height: plot.height).offset(y: plot.minY)
                    ForEach(Self.peaks) { p in
                        Button { select(tour: p.tour) } label: {
                            VStack(spacing: 4) {
                                Text(p.label).font(.caption.weight(.bold)).fixedSize()
                                Circle().fill(Color(hex: p.color)).frame(width: 14, height: 14)
                                    .overlay(Circle().stroke(.white, lineWidth: 2))
                            }
                            .frame(width: 52)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .alignmentGuide(.leading) { d in d.width / 2 - plot.width * p.x / 10 }
                        .alignmentGuide(.top) { d in d.height - 7 - (plot.minY + plot.height * (1 - p.y)) }
                    }
                }
            }
            .frame(height: 140)
            HStack(spacing: 0) {
                ForEach(1...10, id: \.self) { m in
                    Button { select(month: m) } label: {
                        Text(Self.months[m - 1])
                            .font(.caption2.weight(isNow(m) ? .heavy : .semibold))
                            .foregroundStyle(isNow(m) ? Color.white : Theme.secondary)
                            .lineLimit(1).fixedSize()
                            .frame(maxWidth: .infinity, minHeight: 30)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card(padding: 14)
    }

    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct"]

    private var yearMenu: some View {
        let this = Calendar.current.component(.year, from: Date())
        // The next season once this one is over.
        let newest = Calendar.current.component(.month, from: Date()) > 10 ? this + 1 : this
        let years = Array(((this - 2)...newest).reversed())
        return Menu {
            Picker("Season", selection: $year) {
                ForEach(years, id: \.self) { y in Text(String(y)).tag(y) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(String(year)).font(.footnote.weight(.bold))
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Color.white.opacity(0.16), in: Capsule())
        }
    }

    private func isNow(_ month: Int) -> Bool {
        let c = Calendar.current.dateComponents([.year, .month], from: Date())
        return c.year == year && c.month == month
    }

    private func select(month: Int) {
        let hit = races.first { r in r.start.map { Calendar.current.component(.month, from: $0) >= month } ?? false }
        if let hit { onSelect(hit) }
    }

    private func select(tour: String) {
        if let hit = races.first(where: { $0.isGrandTour && $0.name.lowercased().contains(tour) }) { onSelect(hit) }
    }
}

// MARK: - Rankings

/// UCI World Tour ranking and the season's win leaders: podium, then rows with points bars.
struct CyclingRankingsView: View {
    var refresh = 0
    @State private var year = Calendar.current.component(.year, from: Date())
    @AppStorage("cyclingRankingKind") private var kind = 0   // 0 riders, 2 wins

    private struct Line: Identifiable {
        let id: Int
        let rank: Int
        let name: String
        let sub: String
        let country: String?
        let value: String
        let amount: Double
        let team: String
    }

    var body: some View {
        let thisYear = Calendar.current.component(.year, from: Date())
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                // No team ranking: Wikipedia publishes none for the current season.
                TextTabs(items: [0, 2], selection: $kind) { $0 == 0 ? "Riders" : "Most wins" }
                    .onAppear { if kind == 1 { kind = 0 } }
                Spacer()
                Menu {
                    Picker("Season", selection: $year) {
                        ForEach([thisYear, thisYear - 1, thisYear - 2], id: \.self) { y in Text(String(y)).tag(y) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(String(year)).font(.footnote.weight(.bold))
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color.white.opacity(0.16), in: Capsule())
                }
            }
            if kind == 2 {
                Loader(id: "wins-\(year)-\(refresh)", load: { try await CyclingRankings.winLeaders(year) }) { list in
                    table(Self.lines(list), unit: "wins", empty: "No WorldTour results for \(String(year)) yet.")
                }
                Text("Counts one-day wins, overall wins and stage wins in WorldTour races (Wikipedia).")
                    .font(.caption2).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
            } else {
                Loader(id: "uci-rank-\(year)-\(refresh)", load: { try await CyclingRankings.rankings(year) }) { r in
                    table(Self.lines(r.riders), unit: "points", empty: "The \(String(year)) UCI ranking isn’t on Wikipedia yet.")
                }
            }
        }
    }

    private static func lines(_ list: [CyclingRankings.WinLeader]) -> [Line] {
        list.enumerated().map { i, w in
            Line(id: i, rank: i + 1, name: w.name, sub: w.detail, country: w.country, value: String(w.wins), amount: Double(w.wins), team: "")
        }
    }

    private static func lines(_ list: [CyclingRankings.Entry]) -> [Line] {
        list.enumerated().map { i, e in
            let digits = e.value.replacingOccurrences(of: #"[^0-9.]"#, with: "", options: .regularExpression)
            return Line(id: i, rank: e.rank, name: e.name, sub: e.team ?? "", country: e.country, value: e.value,
                        amount: Double(digits) ?? 0, team: e.team ?? "")
        }
    }

    @ViewBuilder private func table(_ list: [Line], unit: String, empty: String) -> some View {
        if list.isEmpty {
            MessageCard(text: empty)
        } else {
            let top = list.count >= 3 ? 3 : 0
            if top == 3 {
                PodiumView(places: list.prefix(3).enumerated().map { i, l in
                    PodiumPlace(place: i + 1, name: l.name, team: l.team, value: "\(l.value) \(unit)")
                })
                .padding(.top, 4)
                .card()
            }
            let most = max(1, list.map(\.amount).max() ?? 1)
            if list.count > top {
                VStack(spacing: 0) {
                    ForEach(Array(list.dropFirst(top))) { l in
                        if l.id > top { Divider().overlay(Theme.separator) }
                        row(l, share: l.amount / most)
                    }
                }
                .card(padding: 14)
            }
        }
    }

    private func row(_ l: Line, share: Double) -> some View {
        NavigationLink(value: Route.rider(name: l.name)) {
            HStack(spacing: 10) {
                Text("\(l.rank)").font(.footnote.weight(.bold)).foregroundStyle(Theme.secondary).frame(width: 24)
                RiderAvatar(name: l.name, team: l.team, size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(l.name).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                        if let c = l.country { Text(c).font(.caption2).foregroundStyle(Theme.secondary) }
                    }
                    if !l.sub.isEmpty { Text(l.sub).font(.caption).foregroundStyle(Theme.secondary).lineLimit(2).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 5) {
                    Text(l.value).font(.subheadline.weight(.bold)).monospacedDigit().fixedSize()
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12)).frame(width: 60, height: 4)
                        Capsule().fill(Color(hex: "5aa9ff")).frame(width: max(4, 60 * share), height: 4)
                    }
                }
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
