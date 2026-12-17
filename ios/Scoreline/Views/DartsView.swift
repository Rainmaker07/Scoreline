import SwiftUI

/// Darts: the PDC Order of Merit (every player opens a page) and the major events from Wikipedia
/// (draw and results; every player in them opens a page too). There is no free live darts API.
struct DartsView: View {
    var refresh = 0
    @State private var showAll = false

    private struct Info {
        let events: [Darts.Event]
        let ranking: [Darts.RankRow]
    }

    var body: some View {
        Loader(id: "darts-events-\(refresh)", load: { () async throws -> Info in
            let events = try await Darts.events()
            var ranking: [Darts.RankRow] = []
            ranking = await Darts.currentOrder(events)
            if ranking.isEmpty, let r = await Darts.rankings() { ranking = Darts.orderOfMerit(r) }
            return Info(events: events, ranking: ranking)
        }) { info in
            VStack(alignment: .leading, spacing: 16) {
                if let lead = info.events.first { hero(lead, info.events.count) }
                if !info.ranking.isEmpty { rankings(info.ranking) }
                Text("Events").font(.title3.weight(.heavy)).padding(.horizontal, 4)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(info.events) { e in
                        NavigationLink { DartsEventPage(event: e) } label: { tile(e) }.buttonStyle(.plain)
                    }
                }
                Text("From Wikipedia (CC BY-SA). No live scores: there is no free darts score feed.")
                    .font(.caption2).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
            }
        }
    }

    /// The first event as a large card.
    private func hero(_ e: Darts.Event, _ count: Int) -> some View {
        NavigationLink { DartsEventPage(event: e) } label: {
            HStack(spacing: 14) {
                Image(systemName: "target").font(.system(size: 34, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 64, height: 64)
                    .background(Circle().fill(LinearGradient(colors: [Color(hex: "c0392b"), Color(hex: "7b241c")], startPoint: .top, endPoint: .bottom)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(Darts.year(e)).font(.caption.weight(.bold)).foregroundStyle(Theme.secondary)
                    Text(e.name).font(.title3.weight(.heavy)).lineLimit(2).minimumScaleFactor(0.8)
                    Text("Draw and results").font(.footnote).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.tertiary)
            }
            .card(padding: 16)
        }
        .buttonStyle(.plain)
    }

    private func rankings(_ rows: [Darts.RankRow]) -> some View {
        let shown = showAll ? Array(rows.prefix(32)) : Array(rows.prefix(10))
        return VStack(spacing: 0) {
            HStack {
                Text("Order of Merit").font(.headline)
                Spacer()
                Text("PDC").font(.caption.weight(.bold)).foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 6)
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, r in
                if i > 0 { Divider().overlay(Theme.separator).padding(.leading, 62) }
                NavigationLink { DartsPlayerPage(name: r.name) } label: {
                    HStack(spacing: 10) {
                        Text(r.rank.isEmpty ? "\(i + 1)" : r.rank).font(.headline).monospacedDigit()
                            .foregroundStyle(i < 3 ? Color.white : Theme.secondary).frame(width: 26)
                        DartsAvatar(name: r.name, size: 38, load: i < 16)
                        ViewThatFits(in: .horizontal) {
                            Text(r.name).font(.body.weight(.medium)).lineLimit(1)
                            Text(r.name).font(.subheadline.weight(.medium)).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        trailing(r)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if rows.count > 10 {
                Button { withAnimation { showAll.toggle() } } label: {
                    Text(showAll ? "Show top 10" : "Show top \(min(rows.count, 32))")
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 2)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    @ViewBuilder private func trailing(_ r: Darts.RankRow) -> some View {
        if !r.country.isEmpty {
            HStack(spacing: 5) {
                Text(Darts.flag(r.country)).font(.title3)
                Text(r.country).font(.caption.weight(.semibold)).foregroundStyle(Theme.secondary)
            }
        } else {
            Text(r.value).font(.subheadline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func tile(_ e: Darts.Event) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "target").font(.headline).foregroundStyle(Color(hex: "e74c3c"))
                Spacer()
                Text(Darts.year(e)).font(.caption.weight(.bold)).foregroundStyle(Theme.secondary)
            }
            Text(e.name).font(.subheadline.weight(.bold)).lineLimit(2).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .topLeading)
        }
        .card(padding: 14)
    }
}

/// Round player picture from the player's Wikipedia article; initials until it loads (or when there is none).
struct DartsAvatar: View {
    let name: String
    var size: CGFloat = 44
    var load = true
    @State private var photo: URL?

    var body: some View {
        Circle().fill(Theme.card2)
            .overlay {
                CachedImage(url: photo) {
                    $0.resizable().scaledToFill().frame(width: size, height: size, alignment: .top).clipped()
                } placeholder: {
                    Text(initials).font(.system(size: size * 0.34, weight: .bold)).foregroundStyle(Theme.secondary)
                }
            }
            .clipShape(Circle())
            .frame(width: size, height: size)
            .task(id: name) { if load { photo = await Darts.photo(name) } }
    }

    private var initials: String {
        name.split(separator: " ").compactMap { $0.first }.prefix(2).map(String.init).joined().uppercased()
    }
}

// MARK: - Event

struct DartsEventPage: View {
    let event: Darts.Event
    @State private var selected = 0

    private var sections: [WikiSectionTables] {
        event.sections.filter { !$0.tables.isEmpty || !$0.results.isEmpty }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Darts.year(event)).font(.subheadline.weight(.bold)).foregroundStyle(Theme.secondary)
                    Text(event.name).font(.system(size: 28, weight: .heavy))
                }
                .padding(.top, 8).padding(.horizontal, 4)
                if sections.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(sections.enumerated()), id: \.element.id) { i, sec in
                                Button { withAnimation(.easeOut(duration: 0.15)) { selected = i } } label: {
                                    Text(sec.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                        .padding(.horizontal, 14).padding(.vertical, 8)
                                        .background(Capsule().fill(selected == i ? Color.white : Color.white.opacity(0.12)))
                                        .foregroundStyle(selected == i ? Color.black : Color.white)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                if sections.indices.contains(selected) {
                    let sec = sections[selected]
                    if !results(sec).isEmpty {
                        VStack(spacing: 10) {
                            ForEach(Array(results(sec).enumerated()), id: \.offset) { _, r in DartsResultRow(text: r) }
                        }
                    }
                    ForEach(Array(sec.tables.enumerated()), id: \.offset) { _, t in DartsTableCard(table: t) }
                }
                Text("From Wikipedia (CC BY-SA).").font(.caption2).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(PageBackground(color: "14402a"))
        .environment(\.pageColor, "14402a")
        .navigationTitle(event.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func results(_ sec: WikiSectionTables) -> [String] { sec.results }
}

/// A match as a score card: both players with their legs / sets, the winner in bold.
private struct DartsResultRow: View {
    let text: String

    var body: some View {
        if let r = Darts.parseResult(text) {
            VStack(spacing: 0) {
                line(r.left, r.a, win: r.a > r.b)
                Divider().overlay(Theme.separator)
                line(r.right, r.b, win: r.b > r.a)
            }
            .card(padding: 12)
        } else {
            Text(text).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).card(padding: 12)
        }
    }

    @ViewBuilder private func line(_ n: String, _ score: Int, win: Bool) -> some View {
        HStack(spacing: 10) {
            nameView(n, win: win)
            Spacer(minLength: 6)
            Text("\(score)").font(.title3.weight(win ? .heavy : .regular)).monospacedDigit()
                .foregroundStyle(win ? Color.white : Theme.secondary)
        }
        .padding(.vertical, 7)
    }

    @ViewBuilder private func nameView(_ n: String, win: Bool) -> some View {
        let label = ViewThatFits(in: .horizontal) {
            Text(n).font(.body.weight(win ? .bold : .regular)).lineLimit(1)
            Text(n).font(.subheadline.weight(win ? .bold : .regular)).lineLimit(1)
        }
        .foregroundStyle(win ? Color.white : Theme.secondary)
        if Darts.looksLikePlayer(n) {
            NavigationLink { DartsPlayerPage(name: n) } label: { label }.buttonStyle(.plain)
        } else {
            label
        }
    }
}

/// A Wikipedia table where every cell that looks like a player's name opens that player.
private struct DartsTableCard: View {
    let table: WikiTable

    var body: some View {
        let header = table.rows.first ?? []
        let rows = Array(table.rows.dropFirst()).filter { $0 != header }
        let widths = columnWidths(header, rows)
        VStack(alignment: .leading, spacing: 6) {
            if !table.caption.isEmpty { CardTitle(table.caption) }
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    row(header, widths, isHeader: true)
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                        Divider().overlay(Theme.separator)
                        row(r, widths, isHeader: false)
                    }
                }
            }
        }
        .card()
    }

    private func columnWidths(_ header: [String], _ rows: [[String]]) -> [CGFloat] {
        let count = max(header.count, rows.map(\.count).max() ?? 0)
        return (0..<count).map { i in
            let longest = ([header] + rows).map { i < $0.count ? $0[i].count : 0 }.max() ?? 0
            return min(max(CGFloat(longest) * 7.2 + 6, 30), 150)
        }
    }

    private func row(_ cells: [String], _ widths: [CGFloat], isHeader: Bool) -> some View {
        HStack(spacing: 8) {
            ForEach(Array(cells.enumerated()), id: \.offset) { i, c in
                cell(c, isHeader: isHeader).frame(width: i < widths.count ? widths[i] : 60, alignment: .leading)
            }
        }
        .font(isHeader ? .caption2.weight(.semibold) : .footnote)
        .foregroundStyle(isHeader ? Theme.secondary : .white)
        .monospacedDigit()
        .padding(.vertical, 6)
    }

    @ViewBuilder private func cell(_ c: String, isHeader: Bool) -> some View {
        if !isHeader && Darts.looksLikePlayer(c) {
            NavigationLink { DartsPlayerPage(name: Darts.clean(c)) } label: {
                Text(Darts.clean(c)).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.75)
            }
            .buttonStyle(.plain)
        } else {
            Text(c).lineLimit(1).minimumScaleFactor(0.75)
        }
    }
}

// MARK: - Player

struct DartsPlayerPage: View {
    let name: String

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Loader(id: "darts-player-\(name)", load: { await Darts.profile(name) }) { p in
                    VStack(spacing: 14) {
                        VStack(spacing: 8) {
                            DartsAvatar(name: p.name, size: 104)
                            Text(p.name).font(.title2.weight(.heavy)).multilineTextAlignment(.center)
                            if let d = p.summary?.description, !d.isEmpty {
                                Text(d).font(.subheadline).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
                            }
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 18)
                        if let r = p.rank {
                            HStack {
                                stat(r.rank, "Order of Merit")
                                if r.country.isEmpty {
                                    stat(r.value, r.valueTitle.isEmpty ? "Value" : r.valueTitle)
                                } else {
                                    stat("\(Darts.flag(r.country)) \(r.country)", "Country")
                                }
                            }
                            .card()
                        }
                        if !p.appearances.isEmpty {
                            VStack(alignment: .leading, spacing: 0) {
                                CardTitle("In this season's events")
                                ForEach(Array(p.appearances.enumerated()), id: \.element.id) { i, a in
                                    if i > 0 { Divider().overlay(Theme.separator) }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(a.event) · \(a.section)").font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                                        Text(a.line).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                                    }
                                    .padding(.vertical, 8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .card()
                        }
                        if let about = p.summary?.extract, !about.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                CardTitle("About")
                                Text(about).font(.subheadline)
                            }
                            .card()
                        }
                        if p.summary == nil && p.rank == nil && p.appearances.isEmpty {
                            MessageCard(text: "No more information about \(p.name).", isError: false)
                        }
                    }
                }
                Text("From Wikipedia (CC BY-SA).").font(.caption2).foregroundStyle(Theme.tertiary)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(PageBackground(color: "14402a"))
        .environment(\.pageColor, "14402a")
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.title2.weight(.heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(label.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
