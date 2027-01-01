import SwiftUI
import UIKit

struct BoxScoreCards: View {
    let league: League
    let summary: J
    let side: Side

    /// Most useful columns first; the rest follow in ESPN's order (swipe sideways).
    private static let preferred: [String: [String]] = [
        "basketball": ["MIN", "PTS", "REB", "AST", "FG", "3PT", "+/-", "FT", "STL", "BLK", "TO", "PF", "OREB", "DREB"],
        "batting": ["AB", "R", "H", "RBI", "BB", "K", "AVG", "HR", "OBP", "SLG"],
        "pitching": ["IP", "H", "R", "ER", "BB", "K", "HR", "ERA", "PC-ST"],
    ]
    private static let dropped: Set<String> = ["H-AB"]
    private static let leaderColumns: [String: Set<String>] = [
        "basketball": ["PTS", "REB", "AST"], "batting": ["H", "RBI", "HR"], "pitching": ["K"],
    ]

    var body: some View {
        let p = summary["boxscore"]["players"].array.first { $0["team"]["id"].str == side.id }
        if let p {
            ForEach(Array(p["statistics"].array.enumerated()), id: \.offset) { _, grp in
                let athletes = grp["athletes"].array
                if !athletes.isEmpty {
                    let kind = league.family == .basketball ? "basketball" : (grp["type"].str.lowercased().contains("pitch") ? "pitching" : "batting")
                    let labels = grp["labels"].array.map(\.str)
                    let order = Self.order(labels, preferred: Self.preferred[kind] ?? [])
                    let pick: ([String]) -> [String] = { row in order.map { $0 < row.count ? row[$0] : "" } }
                    let sections: (String, String) = kind == "pitching" ? ("Starter", "Bullpen")
                        : kind == "batting" ? ("Lineup", "Substitutes") : ("Starters", "Bench")
                    BoxTable(
                        title: side.short + (league.family == .baseball ? " · \(kind.capitalized)" : ""),
                        logo: side.logo, abbr: side.abbr,
                        labels: pick(labels),
                        rows: athletes.map { a in
                            let stats = a["stats"].array.map(\.str)
                            let dnp = stats.isEmpty || a["didNotPlay"].bool == true
                            return BoxRow(
                                id: a["athlete"]["id"].str,
                                name: a["athlete"]["shortName"].string ?? a["athlete"]["displayName"].str,
                                sub: a["athlete"]["position"]["abbreviation"].string ?? a["position"]["abbreviation"].str,
                                bench: a["starter"].bool == false,
                                stats: dnp ? [] : pick(stats),
                                note: dnp ? Self.dnpText(a["reason"].string) : nil,
                                route: .player(leagueId: league.id, playerId: a["athlete"]["id"].str),
                                headshot: a["athlete"]["headshot"]["href"].url
                            )
                        },
                        totals: grp["totals"].array.isEmpty ? [] : pick(Self.alignTotals(grp["totals"].array.map(\.str), labels: labels)),
                        sectionTitles: sections,
                        leaderColumns: Self.leaderColumns[kind] ?? []
                    )
                }
            }
        }
    }

    static func order(_ labels: [String], preferred: [String]) -> [Int] {
        var out = preferred.compactMap { labels.firstIndex(of: $0) }
        for i in labels.indices where !out.contains(i) && !dropped.contains(labels[i]) { out.append(i) }
        return out
    }

    /// ESPN's team totals sometimes leave out the minutes column: pad so values line up.
    static func alignTotals(_ totals: [String], labels: [String]) -> [String] {
        guard totals.count < labels.count else { return totals }
        return Array(repeating: "", count: labels.count - totals.count) + totals
    }

    static func dnpText(_ reason: String?) -> String {
        guard let r = reason?.trimmingCharacters(in: .whitespaces), !r.isEmpty else { return "DNP" }
        return "DNP · " + r.lowercased().capitalized(with: Locale(identifier: "en"))
            .replacingOccurrences(of: "Coach'S", with: "Coach's")
    }
}

struct BoxRow: Identifiable {
    let id: String
    let name: String
    let sub: String
    let bench: Bool
    let stats: [String]
    var note: String? = nil
    let route: Route?
    var headshot: URL? = nil
}

/// Player stat table: starters and bench sections, names pinned on the left with
/// position, stats scroll sideways; players who didn't play are listed compactly.
struct BoxTable: View {
    let title: String
    let logo: URL?
    let abbr: String
    let labels: [String]
    let rows: [BoxRow]
    let totals: [String]
    var sectionTitles: (String, String) = ("Starters", "Bench")
    var leaderColumns: Set<String> = ["PTS", "REB", "AST"]

    private let rowHeight: CGFloat = 32
    private let headerHeight: CGFloat = 26

    private enum Line: Identifiable {
        case header(String)
        case player(BoxRow, shaded: Bool)
        var id: String {
            switch self {
            case .header(let t): return "h-" + t
            case .player(let r, _): return r.id
            }
        }
    }

    private var played: [BoxRow] { rows.filter { $0.note == nil } }
    private var dnp: [BoxRow] { rows.filter { $0.note != nil } }

    /// Starters, then bench; the grey/black shading runs on across both sections.
    private var lines: [Line] {
        let starters = played.filter { !$0.bench }
        let bench = played.filter(\.bench)
        var out: [Line] = []
        let sectioned = !starters.isEmpty && !bench.isEmpty
        var n = 0
        if sectioned { out.append(.header(sectionTitles.0)) }
        for r in starters { out.append(.player(r, shaded: n % 2 == 1)); n += 1 }
        if sectioned { out.append(.header(sectionTitles.1)) }
        for r in bench { out.append(.player(r, shaded: n % 2 == 1)); n += 1 }
        return out
    }

    /// Highest value per leader column (bolded in the table).
    private var maxima: [Int: Double] {
        var out: [Int: Double] = [:]
        for (i, l) in labels.enumerated() where leaderColumns.contains(l) {
            let best = played.compactMap { i < $0.stats.count ? Double($0.stats[i]) : nil }.max() ?? 0
            if best > 0 { out[i] = best }
        }
        return out
    }

    /// One fixed width per column (from its widest value, bold totals included), so every
    /// row, the header and the team row line up exactly.
    private var widths: [CGFloat] {
        let font = UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .bold)
        func w(_ t: String) -> CGFloat { (t as NSString).size(withAttributes: [.font: font]).width }
        return labels.indices.map { i in
            let values = [labels[i]] + played.map { i < $0.stats.count ? $0.stats[i] : "" } + [i < totals.count ? totals[i] : ""]
            return max(30, (values.map(w).max() ?? 0) + 10)
        }
    }

    private var hasPhotos: Bool { rows.contains { $0.headshot != nil } }
    private var minNameWidth: CGFloat { hasPhotos ? 140 : 118 }
    /// Measured width of the table (inside the card).
    @State private var available: CGFloat = 0
    @State private var firstColumn: Int? = 0

    /// How many leading columns fit completely next to the names.
    private func shownColumns(_ widths: [CGFloat]) -> Int {
        let space = (available > 0 ? available : UIScreen.main.bounds.width - 64) - minNameWidth
        var sum: CGFloat = 0, n = 0
        for w in widths { if sum + w > space { break }; sum += w; n += 1 }
        return max(1, n)
    }

    /// The stats viewport is exactly as wide as the whole columns it shows; the names get the rest.
    private func statsWidth(_ widths: [CGFloat]) -> CGFloat {
        widths.prefix(shownColumns(widths)).reduce(0, +)
    }
    private func nameWidth(_ widths: [CGFloat]) -> CGFloat {
        max(minNameWidth, (available > 0 ? available : UIScreen.main.bounds.width - 64) - statsWidth(widths))
    }
    private func fittedWidths(_ widths: [CGFloat]) -> [CGFloat] { widths }

    var body: some View {
        let lines = self.lines
        let maxima = self.maxima
        let widths = self.widths
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                LogoView(url: logo, fallback: abbr, size: 20)
                CardTitle(title)
            }
            HStack(alignment: .top, spacing: 0) {
                // Names column (tappable)
                VStack(alignment: .leading, spacing: 0) {
                    Text("").frame(height: 22)
                    ForEach(lines) { line in
                        switch line {
                        case .header(let t):
                            sectionHeader(t)
                        case .player(let r, _):
                            nameCell(r).frame(height: rowHeight, alignment: .leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if !totals.isEmpty {
                        Text("Team").font(.footnote.weight(.bold))
                            .frame(height: rowHeight, alignment: .leading)
                    }
                }
                .frame(width: nameWidth(widths), alignment: .leading)
                // Stats: one column per stat, snapping column by column. The first view shows only
                // whole columns, stretched to fill the space exactly.
                let fitted = fittedWidths(widths)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(Array(labels.enumerated()), id: \.offset) { i, label in
                            let w = fitted[i]
                            VStack(alignment: .trailing, spacing: 0) {
                                cell(label, width: w)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Theme.secondary)
                                    .frame(height: 22)
                                ForEach(lines) { line in
                                    switch line {
                                    case .header:
                                        Color.clear.frame(width: w, height: headerHeight)
                                    case .player(let r, _):
                                        let v = i < r.stats.count ? r.stats[i] : ""
                                        cell(v, width: w, bold: maxima[i].map { Double(v) == $0 } ?? false)
                                            .font(.footnote)
                                            .frame(height: rowHeight)
                                    }
                                }
                                if !totals.isEmpty {
                                    cell(i < totals.count ? totals[i] : "", width: w)
                                        .font(.footnote.weight(.bold))
                                        .frame(height: rowHeight)
                                }
                            }
                            .id(i)
                        }
                    }
                    .scrollTargetLayout()
                    .monospacedDigit()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $firstColumn, anchor: .leading)
                .frame(width: statsWidth(widths))
                .overlay(alignment: .topTrailing) {
                    if fitted.count > shownColumns(widths) {
                        Image(systemName: "chevron.right").font(.scaled(size: 9, weight: .bold))
                            .foregroundStyle(Theme.tertiary).frame(height: 22).offset(x: 8)
                    }
                }
            }
            // Full-width shading bands behind every other player row.
            .background(alignment: .top) {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 22)
                    ForEach(lines) { line in
                        switch line {
                        case .header: Color.clear.frame(height: headerHeight)
                        case .player(_, let shaded):
                            (shaded ? Color.white.opacity(0.05) : Color.clear)
                                .frame(height: rowHeight)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }
                }
                .padding(.horizontal, -6)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
            if let pct = shootingLine {
                Text(pct).font(.caption).foregroundStyle(Theme.secondary).monospacedDigit()
            }
            if !dnp.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Divider().overlay(Theme.separator).padding(.vertical, 4)
                    ForEach(dnp) { r in
                        HStack(spacing: 6) {
                            Text(r.name).font(.caption.weight(.semibold))
                            Text(r.note ?? "").font(.caption).foregroundStyle(Theme.tertiary).lineLimit(1)
                        }
                        .foregroundStyle(Theme.secondary)
                    }
                }
            }
        }
        .card()
    }

    /// "FG 48.1% · 3PT 38.5% · FT 80.0%" from the team totals.
    private var shootingLine: String? {
        let parts: [String] = ["FG", "3PT", "FT"].compactMap { key in
            guard let i = labels.firstIndex(of: key), i < totals.count else { return nil }
            let n = totals[i].split(separator: "-").compactMap { Double($0) }
            guard n.count == 2, n[1] > 0 else { return nil }
            return String(format: "%@ %.1f%%", key, n[0] / n[1] * 100)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func sectionHeader(_ t: String) -> some View {
        Text(t.uppercased())
            .font(.caption2.weight(.bold)).foregroundStyle(Theme.secondary)
            .frame(height: headerHeight, alignment: .bottomLeading)
            .padding(.bottom, 2)
    }

    private func cell(_ t: String, width: CGFloat, bold: Bool = false) -> some View {
        Text(t).lineLimit(1)
            .fontWeight(bold ? .heavy : nil)
            .frame(width: width, alignment: .trailing)
    }

    @ViewBuilder private func nameCell(_ r: BoxRow) -> some View {
        let label = HStack(spacing: 6) {
            if hasPhotos {
                CachedImage(url: r.headshot) { img in img.resizable().scaledToFill() } placeholder: { Theme.card2 }
                    .frame(width: 22, height: 22).background(Theme.card2).clipShape(Circle())
            }
            Text(r.name).lineLimit(1).minimumScaleFactor(0.75)
            if !r.sub.isEmpty {
                Text(r.sub).font(.scaled(size: 10, weight: .semibold)).foregroundStyle(Theme.secondary)
            }
        }
        .font(.footnote.weight(.medium))
        if let route = r.route {
            NavigationLink(value: route) { label }.buttonStyle(.plain)
        } else {
            label
        }
    }
}

// MARK: - Leaders / decisions
