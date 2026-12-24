import SwiftUI

/// A WorldTour race on a page in its colour: stage races with jerseys and stages, one-day
/// races with podium and result.
struct RaceView: View {
    let race: WTRace
    @State private var tint: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if race.isOneDay {
                    Loader(id: "oneday-\(race.id)", load: { try await WorldTour.oneDay(race) }) { r in
                        OneDayBody(race: race, result: r)
                    }
                } else {
                    let def = WorldTour.def(for: race)
                    Loader(id: "stagerace-\(race.id)",
                           poll: { (e: Edition) in race.isLive && e.winner == nil ? 600 : nil },
                           load: { try await CyclingService.load(def, year: race.year) }) { edition in
                        EditionBody(race: race, edition: edition)
                    }
                }
                Text("From Wikipedia (CC BY-SA).").font(.caption2).foregroundStyle(Theme.tertiary)
            }
            .padding(16)
        }
        .background(PageBackground(color: RaceColors.page(race.name) ?? tint ?? "123a6b"))
        .task {
            guard RaceColors.page(race.name) == nil, let url = await RaceLogos.logo(race) else { return }
            tint = await LogoTint.hex(url)
        }
        .navigationTitle(race.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}

/// Centred logo, name, "2026 · 10. Okt. · 239 km" and tags.
private struct RaceHeader: View {
    let race: WTRace
    let details: [String?]
    var live: String?

    /// The dates without the year, which stands before them.
    static func dates(_ s: String?, _ year: Int) -> String? {
        s.map { Fmt.text($0).replacingOccurrences(of: " \(year)", with: "") }
    }

    var body: some View {
        VStack(spacing: 6) {
            RaceLogo(race: race, size: 76, round: true)
            Text(race.name).font(.system(size: 28, weight: .black)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text(details.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.subheadline).foregroundStyle(.white.opacity(0.8)).multilineTextAlignment(.center)
            if let live { RacingTag(text: live) }
            if race.isMonument { RaceTag(text: "MONUMENT") }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct OneDayBody: View {
    let race: WTRace
    let result: OneDayResult
    @State private var all = false

    var body: some View {
        VStack(spacing: 14) {
            RaceHeader(race: race, details: [String(result.year), RaceHeader.dates(result.dates, result.year), result.distance.map(Self.km)])
            if result.results.isEmpty {
                MessageCard(text: (race.start ?? Date()) > Date() ? "Results appear after the race." : "No result table on Wikipedia yet.")
            } else {
                let top = result.results.count >= 3 ? 3 : 0
                if top == 3 { PodiumView(places: PodiumPlace.top(result.results)).padding(.top, 4).card() }
                let rest = Array(result.results.dropFirst(top))
                if !rest.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        CardTitle("Result")
                        RiderList(riders: all ? rest : Array(rest.prefix(7)))
                        if rest.count > 7 {
                            Divider().overlay(Theme.separator)
                            Button { withAnimation(.snappy) { all.toggle() } } label: {
                                Text(all ? "Show less" : "Show all").font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity).padding(.top, 12).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .card()
                }
            }
            if !result.summary.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    CardTitle("Race summary")
                    ForEach(Array(result.summary.prefix(4).enumerated()), id: \.offset) { _, p in Text(p).font(.subheadline) }
                }
                .card()
            }
        }
    }

    /// "239 km (149 mi)" -> "239 km"
    private static func km(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression)
    }
}

/// A stage race: jerseys, stages as bars with the chosen stage below, classifications.
struct EditionBody: View {
    let race: WTRace
    let edition: Edition
    @State private var tab = 0
    @State private var jersey: JerseyKey = .gc
    @State private var showTeams = false
    @State private var picked: Int?
    @State private var allStages = false

    var body: some View {
        VStack(spacing: 14) {
            header
            if edition.stages.isEmpty {
                MessageCard(text: "\(race.name) \(String(edition.year)) isn’t on Wikipedia yet. The route usually appears after it’s presented.")
            } else {
                jerseys
                Picker("", selection: $tab) {
                    Text("Stages").tag(0)
                    Text("Classifications").tag(1)
                }
                .pickerStyle(.segmented)
                if tab == 0 { stages } else { classifications }
            }
        }
    }

    private var header: some View {
        let racing = edition.winner == nil && edition.lastRaced != nil && race.isLive
        let status: String? = edition.winner != nil ? "Finished" : racing ? nil : (race.start ?? .distantPast) > Date() ? "Upcoming" : nil
        return RaceHeader(race: race, details: [String(edition.year), RaceHeader.dates(edition.dates ?? race.dates, edition.year), status],
                          live: racing ? "RACING · AFTER STAGE \(edition.lastRaced?.n ?? 0)" : nil)
    }

    // MARK: Jerseys

    private var jerseys: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
            ForEach(edition.def.jerseys, id: \.key) { j in
                if let leader = edition.leader(j.key) {
                    NavigationLink(value: Route.rider(name: leader)) { jerseyCard(j, leader) }.buttonStyle(.plain)
                } else {
                    jerseyCard(j, "—")
                }
            }
        }
    }

    private func jerseyCard(_ j: JerseyDef, _ name: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return HStack(spacing: 10) {
            JerseyBadge(color: j.color, dots: j.dots)
            VStack(alignment: .leading, spacing: 1) {
                Text(j.label).font(.caption2).foregroundStyle(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.75)
                Text(name).font(.footnote.weight(.bold)).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
        }
        // Same height for all four cards, whatever the name length.
        .frame(maxWidth: .infinity, minHeight: 46, maxHeight: 46, alignment: .leading)
        .padding(10)
        .background {
            shape.fill(Color.black.opacity(0.42))
            shape.fill(LinearGradient(colors: [Color(hex: j.color).opacity(0.5), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .contentShape(Rectangle())
    }

    // MARK: Stages

    /// The tapped stage, else today's, the last one raced or the first.
    private var current: CyclingStage {
        let list = edition.stages
        if let picked, let s = list.first(where: { $0.n == picked }) { return s }
        if let s = list.first(where: { !$0.isRaced && ($0.date.map { Calendar.current.isDateInToday($0) } ?? false) }) { return s }
        return edition.lastRaced ?? list[0]
    }

    private func move(_ step: Int) {
        let list = edition.stages
        guard let i = list.firstIndex(where: { $0.n == current.n }), list.indices.contains(i + step) else { return }
        withAnimation(.snappy) { picked = list[i + step].n }
    }

    private var stages: some View {
        let now = current
        let following = Array(edition.stages.filter { $0.n > now.n }.prefix(3))
        let rows = allStages ? edition.stages : following
        return VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(edition.stages.count == 1 ? "1 stage" : "\(edition.stages.count) stages").font(.headline)
                    Spacer()
                    Text("Tap or swipe").font(.caption).foregroundStyle(Theme.secondary)
                }
                StageBars(stages: edition.stages, selected: now.n, raced: edition.lastRaced?.n ?? 0) { s in
                    withAnimation(.snappy) { picked = s.n }
                }
                TerrainKey()
            }
            .card()
            stageCard(now)
                .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { v in
                    guard abs(v.translation.width) > 60, abs(v.translation.width) > abs(v.translation.height) * 2 else { return }
                    move(v.translation.width < 0 ? 1 : -1)
                })
            VStack(alignment: .leading, spacing: 0) {
                if !rows.isEmpty { CardTitle(allStages ? "All stages" : "Next stages") }
                ForEach(rows) { s in
                    if s.n != rows.first?.n { Divider().overlay(Theme.separator) }
                    NavigationLink { StageDetailView(edition: edition, stage: s) } label: { StageRow(stage: s) }
                        .buttonStyle(.plain)
                }
                if !rows.isEmpty { Divider().overlay(Theme.separator) }
                Button { withAnimation(.snappy) { allStages.toggle() } } label: {
                    Text(allStages ? "Show less" : "All stages and winners").font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity).padding(.top, rows.isEmpty ? 0 : 12).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .card()
        }
    }

    private func stageCard(_ s: CyclingStage) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        let parts: [String?] = ["Stage \(s.n)", s.kind.label, s.km.map { "\(Int($0.rounded())) km" }, s.date.map { Fmt.date($0) }]
        return VStack(alignment: .leading, spacing: 4) {
            Text(parts.compactMap { $0 }.joined(separator: " · ").uppercased())
                .font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.7))
            Text(s.route).font(.title3.weight(.heavy)).fixedSize(horizontal: false, vertical: true)
            TerrainView(kind: s.kind).frame(height: 70).padding(.vertical, 6)
            if !s.result.isEmpty {
                RiderList(riders: Array(s.result.prefix(3)))
                Divider().overlay(Theme.separator)
            } else if let w = s.winner {
                NavigationLink(value: Route.rider(name: w)) {
                    HStack(spacing: 10) {
                        RiderAvatar(name: w, size: 34)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Stage winner").font(.caption).foregroundStyle(Theme.secondary)
                            Text(w).font(.subheadline.weight(.bold))
                        }
                        Spacer()
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider().overlay(Theme.separator)
            }
            NavigationLink { StageDetailView(edition: edition, stage: s) } label: {
                HStack(spacing: 5) {
                    Text(s.isRaced ? "Full result and race report" : "Stage details")
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity).padding(.top, 10).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            shape.fill(Theme.card)
            shape.fill(LinearGradient(colors: [s.kind.tint.opacity(0.28), .clear], startPoint: .top, endPoint: .center))
        }
    }

    // MARK: Classifications

    private var classifications: some View {
        let j = edition.def.jersey(jersey)
        let list: [RiderResult] = showTeams ? edition.teams : (edition.classifications[jersey] ?? [])
        let podium = !showTeams && list.count >= 3
        return VStack(alignment: .leading, spacing: 12) {
            ChipScroll {
                ForEach(JerseyKey.allCases, id: \.self) { k in
                    Chip(title: classTitle(k), selected: !showTeams && jersey == k) { jersey = k; showTeams = false }
                }
                if !edition.teams.isEmpty {
                    Chip(title: "Teams", selected: showTeams) { showTeams = true }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    if !showTeams { JerseyBadge(color: j.color, size: 18, dots: j.dots) }
                    CardTitle(showTeams ? "Team classification" : j.label)
                }
                if list.isEmpty {
                    Text("Not available yet.").font(.subheadline).foregroundStyle(Theme.secondary)
                }
                if podium { PodiumView(places: PodiumPlace.top(list)) }
                VStack(spacing: 0) { RiderList(riders: podium ? Array(list.dropFirst(3)) : list, teams: showTeams) }
            }
            .card()
        }
    }

    private func classTitle(_ k: JerseyKey) -> String {
        switch k {
        case .gc: return "General"
        case .points: return "Points"
        case .kom: return "Mountains"
        case .youth: return "Young Rider"
        }
    }
}

private struct StageRow: View {
    let stage: CyclingStage

    var body: some View {
        let facts: [String?] = [stage.date.map { Fmt.date($0) }, stage.km.map { "\(Int($0.rounded())) km" }]
        HStack(spacing: 12) {
            Text("\(stage.n)").font(.subheadline.weight(.heavy)).foregroundStyle(stage.kind.tint)
                .frame(width: 34, height: 34)
                .background(stage.kind.tint.opacity(0.2), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(stage.route).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(facts.compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.secondary)
                if let w = stage.winner, !w.isEmpty {
                    Text("Winner: \(w)").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 4)
            TerrainView(kind: stage.kind).frame(width: 62, height: 26)
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}
