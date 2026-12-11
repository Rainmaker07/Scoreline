import SwiftUI

/// Darts: the PDC Order of Merit (every player opens a page) and the major events from Wikipedia
/// (draw and results; every player in them opens a page too). There is no free live darts API.
struct DartsView: View {
    var refresh = 0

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
            VStack(alignment: .leading, spacing: 14) {
                if !info.ranking.isEmpty { rankings(info.ranking) }
                Text("Events").font(.title3.weight(.bold)).padding(.horizontal, 4)
                ForEach(info.events) { e in
                    NavigationLink { DartsEventPage(event: e) } label: { row(e) }.buttonStyle(.plain)
                }
                Text("From Wikipedia (CC BY-SA). No live scores: there is no free darts score feed.")
                    .font(.caption2).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
            }
        }
    }

    private func rankings(_ rows: [Darts.RankRow]) -> some View {
        VStack(spacing: 0) {
            Text("Order of Merit").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
            HStack {
                Text("Player").frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 78)
                Text(rows.first.map { $0.valueTitle.isEmpty ? "Value" : $0.valueTitle } ?? "")
            }
            .font(.subheadline).foregroundStyle(Theme.secondary)
            .padding(.horizontal, 14).padding(.bottom, 4)
            ForEach(Array(rows.prefix(32).enumerated()), id: \.element.id) { i, r in
                NavigationLink { DartsPlayerPage(name: r.name) } label: {
                    HStack(spacing: 10) {
                        Text(r.rank.isEmpty ? "\(i + 1)" : r.rank).font(.title3.weight(.semibold)).monospacedDigit().frame(width: 28)
                        DartsAvatar(name: r.name, size: 44, load: i < 16)
                        Text(r.name).font(.title3.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
                        Spacer(minLength: 4)
                        Text(r.value).font(.subheadline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 6)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func row(_ e: Darts.Event) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "target").font(.title3).frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(e.name).font(.headline).lineLimit(1)
                Text(e.title.hasPrefix("PDC") ? "Current" : String(e.title.prefix(4)))
                    .font(.caption).foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.tertiary)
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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(event.title).font(.system(size: 24, weight: .heavy)).padding(.top, 8)
                ForEach(event.sections) { sec in
                    if !sec.tables.isEmpty || !sec.results.isEmpty {
                        Text(sec.title).font(.title3.weight(.bold)).padding(.horizontal, 4)
                        if !sec.results.isEmpty {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(sec.results.enumerated()), id: \.offset) { i, r in
                                    if i > 0 { Divider().overlay(Theme.separator) }
                                    DartsResultRow(text: r)
                                }
                            }
                            .card()
                        }
                        ForEach(Array(sec.tables.enumerated()), id: \.offset) { _, t in DartsTableCard(table: t) }
                    }
                }
                Text("From Wikipedia (CC BY-SA).").font(.caption2).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(PageBackground())
        .navigationTitle(event.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}

/// "Player A 6–3 Player B": both names open their player page, the winner in bold.
private struct DartsResultRow: View {
    let text: String

    var body: some View {
        if let r = Darts.parseResult(text) {
            HStack(spacing: 8) {
                name(r.left, bold: r.a > r.b).frame(maxWidth: .infinity, alignment: .leading)
                Text("\(r.a)–\(r.b)").font(.subheadline.weight(.bold)).monospacedDigit()
                name(r.right, bold: r.b > r.a).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.vertical, 8)
        } else {
            Text(text).font(.subheadline).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func name(_ n: String, bold: Bool) -> some View {
        if Darts.looksLikePlayer(n) {
            NavigationLink { DartsPlayerPage(name: n) } label: {
                Text(n).font(.subheadline.weight(bold ? .bold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .buttonStyle(.plain)
        } else {
            Text(n).font(.subheadline.weight(bold ? .bold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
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
                                stat(r.value, r.valueTitle.isEmpty ? "Value" : r.valueTitle)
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
