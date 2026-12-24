import UIKit
import SwiftUI

// MARK: - Rider page

struct RiderPageView: View {
    let name: String
    @State private var team: String?

    var body: some View {
        ScrollView {
            Loader(id: "riderpage-\(name)", load: { try await CyclingPeople.rider(name) }) { p in
                VStack(spacing: 14) {
                    DetailHeader(image: p.image, isLogo: false, title: p.name, subtitle: p.description, color: RaceColors.team(p.currentTeam) ?? "123a6b",
                                 customPhoto: .rider, customName: name,
                                 trailing: AnyView(FavoriteButton(favorite: Favorite(kind: .rider, leagueId: "cycling", entityId: name, name: name, abbr: "", logo: nil))))
                    VStack(spacing: 14) {
                        if let team = p.currentTeam {
                            NavigationLink(value: Route.cyclingTeam(team)) {
                                HStack {
                                    TeamLogoBadge(name: team, logo: nil)
                                    Text(team).font(.headline)
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(Theme.secondary)
                                }
                                .card()
                            }
                            .buttonStyle(.plain)
                        }
                        RiderFacts(info: p.info)
                        TrophyCabinet(trophies: CyclingTrophies(p.majorWins))
                        InfoList(title: "Profile", rows: p.info.filter { !["Height", "Weight", "Rider type"].contains($0.label) })
                        RiderSeasonCard(name: name)
                        if !p.teams.isEmpty {
                            VStack(alignment: .leading, spacing: 0) {
                                CardTitle("Teams")
                                ForEach(Array(p.teams.enumerated()), id: \.offset) { i, t in
                                    if i > 0 { Divider().overlay(Theme.separator) }
                                    NavigationLink(value: Route.cyclingTeam(t.team)) {
                                        HStack {
                                            Text(t.years).font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondary).frame(width: 90, alignment: .leading)
                                            Text(t.team).font(.subheadline)
                                            Spacer()
                                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.tertiary)
                                        }
                                        .padding(.vertical, 8)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .card()
                        }
                        ForEach(Array(p.majorWins.enumerated()), id: \.offset) { _, group in
                            DisclosureCard(title: "Major wins · \(group.category)", items: group.items)
                        }
                        if let e = p.extract {
                            VStack(alignment: .leading, spacing: 8) {
                                CardTitle("About")
                                Text(e).font(.subheadline)
                                Text("Wikipedia (CC BY-SA)").font(.caption2).foregroundStyle(Theme.tertiary)
                            }
                            .card()
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 40)
                .onAppear { team = p.currentTeam }
            }
        }
        .background(PageBackground(color: RaceColors.team(team) ?? "123a6b"))
        .navigationTitle("Rider")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}

struct DisclosureCard: View {
    let title: String
    let items: [String]
    @State private var open = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.snappy) { open.toggle() } } label: {
                HStack {
                    CardTitle(title)
                    Spacer()
                    Text("\(items.count)").font(.footnote.weight(.bold)).foregroundStyle(Theme.secondary)
                    Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.secondary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                    Text(it).font(.subheadline).padding(.vertical, 5)
                        .overlay(alignment: .top) { Divider().overlay(Theme.separator) }
                }
            }
        }
        .card()
    }
}

/// The rider's stage wins, top-10s and classification placings in this season's Grand Tours.
private struct RiderSeasonCard: View {
    let name: String
    var body: some View {
        Loader(id: "season-\(name)", load: { await Self.load(name) }) { rows in
            if !rows.isEmpty {
                InfoList(title: "This season · Grand Tours", rows: rows)
            }
        }
    }

    static func load(_ name: String) async -> [InfoRow] {
        let year = Calendar.current.component(.year, from: Date())
        let key = name.lowercased()
        var out: [InfoRow] = []
        for def in TourDef.all {
            guard let e = try? await CyclingService.load(def, year: year) else { continue }
            if let gc = e.classifications[.gc]?.first(where: { $0.name.lowercased() == key }) {
                out.append(InfoRow(label: "\(def.short) · GC", value: BBL.ordinal(gc.rank)))
            }
            for k in [JerseyKey.points, .kom, .youth] {
                if let r = e.classifications[k]?.first(where: { $0.name.lowercased() == key }), r.rank <= 3 {
                    out.append(InfoRow(label: "\(def.short) · \(def.jersey(k).label)", value: BBL.ordinal(r.rank)))
                }
            }
            for s in e.stages {
                if s.winner?.lowercased() == key {
                    out.append(InfoRow(label: "\(def.short) · Stage \(s.n)", value: "🏆 Won"))
                } else if let r = s.result.first(where: { $0.name.lowercased() == key }), r.rank <= 10 {
                    out.append(InfoRow(label: "\(def.short) · Stage \(s.n)", value: BBL.ordinal(r.rank)))
                }
            }
        }
        return out
    }
}

// MARK: - Cycling team page

struct CyclingTeamView: View {
    let name: String
    @State private var tint: String?
    var body: some View {
        ScrollView {
            Loader(id: "cteam-\(name)", load: { try await CyclingPeople.team(name) }) { t in
                VStack(spacing: 14) {
                    DetailHeader(image: t.image, isLogo: true, title: t.name, subtitle: nil, color: pageColor, customPhoto: .team, customName: name)
                    VStack(spacing: 14) {
                        InfoList(title: "Team", rows: t.info)
                        if let roster = t.roster { RosterCard(table: roster) }
                        if let wins = t.wins { WikiTableCard(table: WikiTable(caption: t.winsYear.map { "Season wins \($0)" } ?? "Season wins", rows: wins.rows)) }
                        if t.roster == nil && t.wins == nil && t.info.isEmpty {
                            MessageCard(text: "No team details found on Wikipedia for \(name).")
                        }
                        if let e = t.extract {
                            VStack(alignment: .leading, spacing: 8) {
                                CardTitle("About")
                                Text(e).font(.subheadline)
                                Text("Wikipedia (CC BY-SA)").font(.caption2).foregroundStyle(Theme.tertiary)
                            }
                            .card()
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 40)
                .task { if RaceColors.team(name) == nil, let u = t.image { tint = await LogoTint.hex(u) } }
            }
        }
        .background(PageBackground(color: pageColor))
        .navigationTitle("Team")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private var pageColor: String { RaceColors.team(name) ?? tint ?? "123a6b" }
}

/// The team's riders with picture, age and birthday; each opens the rider page.
struct RosterCard: View {
    struct Rider: Identifiable, Hashable {
        var id: String { name }
        let name: String
        let country: String
        var born: Date?
    }

    let table: WikiTable

    var body: some View {
        let riders = Self.riders(table)
        if riders.count < 3 {
            WikiTableCard(table: WikiTable(caption: "Roster", rows: table.rows))
        } else {
            VStack(alignment: .leading, spacing: 0) {
                CardTitle("Roster")
                ForEach(riders) { r in
                    if r.id != riders.first?.id { Divider().overlay(Theme.separator) }
                    NavigationLink(value: Route.rider(name: r.name)) { row(r) }.buttonStyle(.plain)
                }
            }
            .card()
        }
    }

    private func row(_ r: Rider) -> some View {
        HStack(spacing: 10) {
            RiderAvatar(name: r.name, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(r.name).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                Text(r.country).font(.caption2.weight(.semibold)).foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 6)
            if let born = r.born {
                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(Self.age(born)) years").font(.footnote.weight(.semibold))
                    Text(Fmt.dateYear(born)).font(.caption).foregroundStyle(Theme.secondary)
                }
                .monospacedDigit()
                .fixedSize()
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    /// Reads "Name (XXX)" cells and the birthday that follows; Wikipedia repeats the name cell.
    static func riders(_ t: WikiTable) -> [Rider] {
        var out: [Rider] = []
        for cells in t.rows.dropFirst() {
            var current: Int?
            for cell in cells {
                let (name, country) = CyclingService.splitRider(cell.trimmingCharacters(in: .whitespaces))
                if let country {
                    if let i = out.firstIndex(where: { $0.name == name }) {
                        current = i
                    } else {
                        out.append(Rider(name: name, country: country))
                        current = out.count - 1
                    }
                } else if let i = current, out[i].born == nil {
                    out[i].born = birthday(cell)
                }
            }
        }
        return out
    }

    private static func birthday(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        if let r = s.range(of: #"\d{4}-\d{2}-\d{2}"#, options: .regularExpression) {
            f.dateFormat = "yyyy-MM-dd"
            return f.date(from: String(s[r]))
        }
        if let r = s.range(of: #"\d{1,2} [A-Z][a-z]+ \d{4}"#, options: .regularExpression) {
            f.dateFormat = "d MMMM yyyy"
            return f.date(from: String(s[r]))
        }
        return nil
    }

    private static func age(_ born: Date) -> Int {
        Calendar.current.dateComponents([.year], from: born, to: Date()).year ?? 0
    }
}

/// Race logo from Wikipedia (English article, then German). Transparent logos sit
/// directly on the card; dark ones and logos with their own white background get a
/// soft light tile (white margins trimmed). The flag / map icon when no logo exists.
struct RaceLogo: View {
    let race: WTRace
    var size: CGFloat = 34
    /// On a round badge (the calendar and the race pages).
    var round = false
    @State private var prepared: PreparedLogo?

    var body: some View {
        Group {
            if let p = prepared {
                let light = p.needsTile || (round && p.darkParts)
                Image(uiImage: p.image).resizable().scaledToFit()
                    .padding(round ? size * 0.17 : p.needsTile ? 3 : 0)
                    .frame(width: size, height: size)
                    .background(light ? Color.white.opacity(0.94) : round ? Color.black.opacity(0.45) : .clear,
                                in: RoundedRectangle(cornerRadius: round ? size / 2 : 8, style: round ? .circular : .continuous))
            } else {
                Image(systemName: race.isOneDay ? "flag.checkered" : "map")
                    .font(.system(size: size * (round ? 0.38 : 0.5)))
                    .foregroundStyle(race.isGrandTour ? Color.yellow : Theme.secondary)
                    .frame(width: size, height: size)
                    .background(round ? Color.black.opacity(0.45) : .clear, in: Circle())
            }
        }
        .frame(width: size, height: size)
        .task(id: race.id) {
            guard let url = await RaceLogos.logo(race), let img = await ImageStore.shared.image(url) else { return }
            prepared = await LogoPrep.prepare(img, key: url.absoluteString)
        }
    }
}

struct PreparedLogo {
    let image: UIImage
    let needsTile: Bool
    /// Partly dark lettering: unreadable on a dark round badge.
    var darkParts = false
}

/// Looks at a logo once: trims empty or white margins, and decides whether it needs a
/// light tile (no transparency, or dark artwork that would vanish on a dark card).
enum LogoPrep {
    private static let cache = LockedCache<String, PreparedLogo>()

    static func prepare(_ img: UIImage, key: String) async -> PreparedLogo {
        if let hit = cache[key] { return hit }
        let result = await Task.detached(priority: .utility) { analyse(img) }.value
        cache[key] = result
        return result
    }

    private static func analyse(_ img: UIImage) -> PreparedLogo {
        guard let cg = img.cgImage else { return PreparedLogo(image: img, needsTile: true) }
        // Draw into a small RGBA buffer to inspect the pixels.
        let w = min(cg.width, 160), h = max(1, Int(Double(cg.height) * Double(w) / Double(max(cg.width, 1))))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return PreparedLogo(image: img, needsTile: true) }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let raw = ctx.data else { return PreparedLogo(image: img, needsTile: true) }
        // Rows in memory run top to bottom.
        let px = raw.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var transparent = 0, opaque = 0, white = 0, dark = 0, lumSum = 0.0
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                let a = Double(px[i + 3]) / 255
                if a < 0.1 { transparent += 1; continue }
                let r = Double(px[i]) / 255 / a, g = Double(px[i + 1]) / 255 / a, b = Double(px[i + 2]) / 255 / a
                let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                let isWhite = lum > 0.94 && a > 0.9
                if isWhite {
                    white += 1
                } else {
                    opaque += 1
                    if lum < 0.2 { dark += 1 }
                    lumSum += lum
                    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }
        let hasAlpha = Double(transparent) / Double(w * h) > 0.08
        let meanLum = opaque > 0 ? lumSum / Double(opaque) : 1
        // Transparent and light enough for a dark card: no tile.
        let needsTile = !hasAlpha || meanLum < 0.38
        // Trim margins (white or transparent) with a little breathing room.
        var out = img
        if maxX > minX, maxY > minY {
            let sx = Double(cg.width) / Double(w), sy = Double(cg.height) / Double(h)
            let pad = 2.0
            let rect = CGRect(x: max(0, (Double(minX) - pad) * sx),
                              y: max(0, (Double(minY) - pad) * sy),
                              width: (Double(maxX - minX) + 2 * pad + 1) * sx,
                              height: (Double(maxY - minY) + 2 * pad + 1) * sy)
                .intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            if let c = cg.cropping(to: rect.integral) { out = UIImage(cgImage: c, scale: img.scale, orientation: img.imageOrientation) }
        }
        // Dark parts inside a white shape are readable as they are.
        let darkParts = Double(dark) > Double(opaque) * 0.12 && white < opaque / 2
        return PreparedLogo(image: out, needsTile: needsTile, darkParts: darkParts)
    }

    /// A logo on a plain background (white box, black box): that background colour made
    /// transparent, flood-filled from the corners. Logos with transparency are returned as-is.
    static func knockOut(_ img: UIImage, key: String) async -> UIImage {
        if let hit = knocked[key] { return hit }
        let result = await Task.detached(priority: .utility) { () -> UIImage in
            guard let cg = img.cgImage else { return img }
            let w = cg.width, h = cg.height
            guard w > 4, h > 4, w * h < 4_000_000,
                  let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let raw = ctx.data else { return img }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            let px = raw.bindMemory(to: UInt8.self, capacity: w * h * 4)
            func at(_ x: Int, _ y: Int) -> Int { (y * w + x) * 4 }
            // Already transparent at a corner: nothing to do.
            if px[at(0, 0) + 3] < 250 { return img }
            let bg = (Int(px[0]), Int(px[1]), Int(px[2]))
            func close(_ i: Int) -> Bool {
                abs(Int(px[i]) - bg.0) + abs(Int(px[i + 1]) - bg.1) + abs(Int(px[i + 2]) - bg.2) < 60 && px[i + 3] > 200
            }
            var seen = [Bool](repeating: false, count: w * h)
            var stack = [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)]
            while let point = stack.popLast() {
                let x = point.0, y = point.1
                guard x >= 0, y >= 0, x < w, y < h, !seen[y * w + x] else { continue }
                seen[y * w + x] = true
                let i = at(x, y)
                guard close(i) else { continue }
                px[i] = 0; px[i + 1] = 0; px[i + 2] = 0; px[i + 3] = 0
                stack.append((x + 1, y)); stack.append((x - 1, y)); stack.append((x, y + 1)); stack.append((x, y - 1))
            }
            guard let out = ctx.makeImage() else { return img }
            return UIImage(cgImage: out, scale: img.scale, orientation: img.imageOrientation)
        }.value
        knocked[key] = result
        return result
    }
    private static let knocked = LockedCache<String, UIImage>()
}

/// Competition logo with its plain background removed (e.g. ESPN's World Cup logo).
struct CleanLogo: View {
    let url: URL?
    var size: CGFloat = 16
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFit() } else { Color.clear }
        }
        .frame(width: size, height: size)
        .task(id: url) {
            guard let url, let img = await ImageStore.shared.image(url) else { return }
            image = await LogoPrep.knockOut(img, key: url.absoluteString)
        }
    }
}

enum RaceLogos {
    static func logo(_ race: WTRace) async -> URL? {
        if let gt = TourDef.all.first(where: { race.name.lowercased().contains($0.name.lowercased()) || race.name.lowercased().contains($0.wiki.lowercased()) }),
           race.isGrandTour {
            return LogoAssets.grandTour(gt.id)
        }
        return await WikiLogo.eventLogo(english: race.name, germanQueries: germanQueries(race.name))
    }

    /// German article searches: the race name, then the name with "Radrennen".
    static func germanQueries(_ name: String) -> [String] {
        let n = name.replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "/ ", with: "")
        return [n, "\(n) Radrennen"]
    }
}
