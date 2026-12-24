import SwiftUI
import UIKit

// The cycling look: race and team colours, podium, jerseys, terrain and stage bars.

// MARK: - Colours

/// Page colours of the big races and the WorldTeams (hex). Others get their logo's colour.
enum RaceColors {
    private static let races: [(String, String)] = [
        ("tour de france", "a07800"), ("italia", "b04f73"), ("vuelta a espana", "a82430"), ("la vuelta", "a82430"),
        ("strade bianche", "8a2331"), ("san remo", "1b5fae"), ("sanremo", "1b5fae"), ("flanders", "8a6d00"),
        ("roubaix", "7a4a1c"), ("bastogne", "a8242e"), ("lombardia", "0f7a64"), ("nice", "1f6fae"),
        ("tirreno", "1c5f9e"), ("catalunya", "a8242e"), ("basque", "1f7a3c"), ("itzulia", "1f7a3c"),
        ("romandie", "1f7a3c"), ("suisse", "a8202c"), ("dauphine", "2a6aa8"), ("auvergne", "2a6aa8"),
        ("pologne", "a8202c"), ("down under", "a8501c"), ("uae tour", "1f6b46"), ("omloop", "24356e"),
        ("cadel", "1673a3"), ("san sebastian", "1b5fae"), ("amstel", "a8202c"), ("wallonne", "8a6d00"),
        ("quebec", "1c4f9e"), ("montreal", "1c4f9e"), ("hamburg", "a8202c"), ("renewi", "a8501c"),
        ("guangxi", "1f7a5c"), ("frankfurt", "1f7a3c"), ("copenhagen", "a8202c"),
    ]

    private static let teams: [(String, String)] = [
        ("uae", "9c1c28"), ("visma", "a07f00"), ("red bull", "1f3f7a"), ("bora", "1f3f7a"), ("lidl", "b3202c"),
        ("quick", "1d4fa3"), ("decathlon", "1f7fd1"), ("ag2r", "1f7fd1"), ("movistar", "0b5fae"), ("ineos", "a8321f"),
        ("groupama", "1f3f8f"), ("fdj", "1f3f8f"), ("ef education", "b8386f"), ("alpecin", "2066a8"),
        ("bahrain", "a0451f"), ("astana", "0f7a94"), ("jayco", "4a3590"), ("picnic", "a8481a"), ("cofidis", "b3202c"),
        ("intermarche", "2a4a9e"), ("lotto", "a8202c"), ("uno-x", "a02a2a"), ("tudor", "7a1420"), ("q36", "7a1f3d"),
        ("nsn", "1a4f8f"), ("israel", "1a4f8f"), ("totalenergies", "1f4f9c"), ("arkea", "a8202c"),
    ]

    private static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en")).lowercased()
    }

    static func page(_ race: String) -> String? {
        let n = fold(race)
        return races.first { n.contains($0.0) }?.1
    }

    static func team(_ name: String?) -> String? {
        guard let name, !name.isEmpty else { return nil }
        let n = fold(name)
        return teams.first { n.contains($0.0) }?.1
    }
}

/// The main colour of a logo, made dark enough for a page behind white text.
enum LogoTint {
    private static let cache = LockedCache<String, String>()

    static func hex(_ url: URL) async -> String? {
        if let hit = cache[url.absoluteString] { return hit }
        guard let img = await ImageStore.shared.image(url) else { return nil }
        let found: String? = await Task.detached(priority: .utility) { analyse(img) }.value
        if let found { cache[url.absoluteString] = found }
        return found
    }

    private static func analyse(_ img: UIImage) -> String? {
        let n = 40
        guard let cg = img.cgImage,
              let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let raw = ctx.data else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        let px = raw.bindMemory(to: UInt8.self, capacity: n * n * 4)
        // Twelve hue groups, weighted by how colourful the pixels are.
        var weight = [Double](repeating: 0, count: 12)
        var hues = [Double](repeating: 0, count: 12)
        for i in 0..<(n * n) {
            let a = Double(px[i * 4 + 3]) / 255
            if a < 0.5 { continue }
            let r = Double(px[i * 4]) / 255 / a
            let g = Double(px[i * 4 + 1]) / 255 / a
            let b = Double(px[i * 4 + 2]) / 255 / a
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, al: CGFloat = 0
            UIColor(red: min(r, 1), green: min(g, 1), blue: min(b, 1), alpha: 1).getHue(&h, saturation: &s, brightness: &v, alpha: &al)
            if s < 0.35 || v < 0.2 { continue }
            let k = min(11, Int(h * 12))
            weight[k] += Double(s * v)
            hues[k] += Double(h) * Double(s * v)
        }
        guard let best = weight.indices.max(by: { weight[$0] < weight[$1] }), weight[best] > 12 else { return nil }
        let hue = CGFloat(hues[best] / weight[best])
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, al: CGFloat = 0
        UIColor(hue: hue, saturation: 0.8, brightness: 0.55, alpha: 1).getRed(&r, green: &g, blue: &b, alpha: &al)
        return String(format: "%02x%02x%02x", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

/// The UCI rainbow stripes.
struct RainbowBar: View {
    static let colors: [Color] = [Color(hex: "0072bc"), Color(hex: "e4002b"), Color(hex: "1c1c1c"), Color(hex: "ffc72c"), Color(hex: "00953b")]
    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<5, id: \.self) { i in Rectangle().fill(Self.colors[i]) }
        }
        .frame(height: 4)
        .clipShape(Capsule())
    }
}

struct RaceTag: View {
    let text: String
    var color = Color(hex: "ffd34d")
    var body: some View {
        Text(text).font(.system(size: 10, weight: .heavy)).foregroundStyle(color)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 7).padding(.vertical, 4)
            .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

struct RacingTag: View {
    var text = "RACING"
    var body: some View {
        HStack(spacing: 5) {
            LivePulse()
            Text(text).font(.system(size: 10, weight: .heavy))
        }
        .foregroundStyle(.white)
        .fixedSize()
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - Riders

/// Round rider picture on the team colour (own photo, else Wikipedia, else initials).
struct RiderAvatar: View {
    let name: String
    var team = ""
    var size: CGFloat = 34
    var ring: Color?
    @State private var found: (name: String, url: URL?)?

    var body: some View {
        CustomPhotoOr(kind: .rider, name: name, size: size) { picture }
            .overlay { if let ring { Circle().stroke(ring, lineWidth: 2.5) } }
    }

    private var picture: some View {
        let hex = RaceColors.team(team) ?? "3a5a86"
        let url: URL? = found?.name == name ? found?.url : nil
        return CachedImage(url: url) {
            $0.resizable().scaledToFill().frame(width: size, height: size, alignment: .top).clipped()
        } placeholder: {
            Text(Self.initials(name)).font(.system(size: size * 0.34, weight: .heavy)).foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .background(LinearGradient(colors: [Color(hex: hex), Color.deep(hex, 0.6)], startPoint: .top, endPoint: .bottom))
        .clipShape(Circle())
        .task(id: name) {
            guard found?.name != name else { return }
            let u = await PlayerPhotos.best(primary: nil, name: name, team: "", football: false)
            found = (name, u)
        }
    }

    /// "Mathieu van der Poel" -> "MP"
    static func initials(_ name: String) -> String {
        let words = name.split(separator: " ").filter { $0.first?.isUppercase == true }
        guard let a = words.first?.first else { return "" }
        guard words.count > 1, let b = words.last?.first else { return String(a) }
        return "\(a)\(b)"
    }
}

/// Winner's picture and name beside a race.
struct WinnerLabel: View {
    let name: String
    var color: Color = .white
    var body: some View {
        HStack(spacing: 8) {
            RiderAvatar(name: name, size: 36)
            Text(name).font(.caption.weight(.semibold)).foregroundStyle(color)
                .lineLimit(3).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(width: 116)
    }
}

struct PodiumPlace: Identifiable, Hashable {
    var id: Int { place }
    let place: Int
    let name: String
    let team: String
    let value: String

    static func top(_ list: [RiderResult]) -> [PodiumPlace] {
        list.prefix(3).enumerated().map { PodiumPlace(place: $0.offset + 1, name: $0.element.name, team: $0.element.team, value: $0.element.value) }
    }
}

/// First, second and third on steps.
struct PodiumView: View {
    let places: [PodiumPlace]
    private static let gold = Color(hex: "ffd34d")
    private static let silver = Color(hex: "cfd6e0")
    private static let bronze = Color(hex: "d99a63")

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            column(2, height: 62, photo: 52, color: Self.silver)
            column(1, height: 84, photo: 64, color: Self.gold)
            column(3, height: 48, photo: 48, color: Self.bronze)
        }
    }

    @ViewBuilder private func column(_ place: Int, height: CGFloat, photo: CGFloat, color: Color) -> some View {
        if let p = places.first(where: { $0.place == place }) {
            NavigationLink(value: Route.rider(name: p.name)) {
                VStack(spacing: 4) {
                    RiderAvatar(name: p.name, team: p.team, size: photo, ring: color).padding(.bottom, 4)
                    Text(p.name).font(.footnote.weight(.bold)).multilineTextAlignment(.center)
                        .lineLimit(3).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
                    Text(p.value).font(.caption).foregroundStyle(Theme.secondary).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text("\(place)").font(.system(size: 26, weight: .black)).foregroundStyle(color)
                        .padding(.top, 8)
                        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .top)
                        .background(LinearGradient(colors: [color.opacity(0.4), color.opacity(0.06)], startPoint: .top, endPoint: .bottom),
                                    in: UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 4, bottomTrailingRadius: 4, topTrailingRadius: 12))
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
        }
    }
}

// MARK: - Jerseys

extension JerseyDef {
    /// The colour of the dots on a dotted mountains jersey.
    var dots: String? {
        if label.contains("Pois") { return "ef4444" }
        if label.contains("Lunares") { return "2f80ed" }
        return nil
    }
}

struct JerseyBadge: View {
    let color: String
    var size: CGFloat = 26
    var dots: String? = nil

    var body: some View {
        shirt.foregroundStyle(dots == nil ? Color(hex: color) : .white)
            .overlay {
                if let dots { JerseyDots().fill(Color(hex: dots)).mask(shirt) }
            }
            .shadow(color: .black.opacity(0.4), radius: 1)
    }

    private var shirt: some View { Image(systemName: "tshirt.fill").font(.system(size: size)) }
}

private struct JerseyDots: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let step = r.width / 5
        let d = step * 0.62
        for row in 0..<6 {
            for col in 0..<6 {
                let x = CGFloat(col) * step + (row % 2 == 0 ? 0 : step / 2)
                p.addEllipse(in: CGRect(x: r.minX + x - d / 2, y: r.minY + CGFloat(row) * step, width: d, height: d))
            }
        }
        return p
    }
}

/// The world champion's white jersey with the rainbow stripes.
struct RainbowJersey: View {
    var size: CGFloat = 26
    var body: some View {
        shirt.foregroundStyle(.white)
            .overlay {
                VStack(spacing: 0) { ForEach(0..<5, id: \.self) { i in Rectangle().fill(RainbowBar.colors[i]) } }
                    .frame(height: size * 0.34)
                    .mask(shirt)
            }
    }

    private var shirt: some View { Image(systemName: "tshirt.fill").font(.system(size: size)) }
}

// MARK: - Terrain

extension StageKind {
    var tint: Color {
        switch self {
        case .flat: return Color(hex: "4ade80")
        case .hilly: return Color(hex: "fbbf24")
        case .mountain: return Color(hex: "f87171")
        case .itt, .ttt: return Color(hex: "60a5fa")
        }
    }

    /// Bar height, 0...1.
    var level: CGFloat {
        switch self {
        case .flat: return 0.3
        case .hilly: return 0.58
        case .mountain: return 1
        case .itt, .ttt: return 0.43
        }
    }

    /// A stylised outline of the terrain type (not the real profile), heights 0...1.
    var outline: [CGPoint] {
        let y: [CGFloat]
        switch self {
        case .flat: y = [0.16, 0.24, 0.18, 0.30, 0.21, 0.27, 0.24]
        case .hilly: y = [0.16, 0.40, 0.25, 0.58, 0.34, 0.64, 0.40, 0.70, 0.54]
        case .mountain: y = [0.14, 0.25, 0.72, 0.34, 0.84, 0.40, 0.72, 0.95]
        case .itt, .ttt: y = [0.28, 0.34, 0.25, 0.40, 0.31, 0.37]
        }
        return y.enumerated().map { CGPoint(x: CGFloat($0.offset) / CGFloat(y.count - 1), y: $0.element) }
    }
}

struct OutlineShape: Shape {
    let points: [CGPoint]
    var closed = false
    func path(in r: CGRect) -> Path {
        var p = Path()
        for (i, q) in points.enumerated() {
            let at = CGPoint(x: r.minX + q.x * r.width, y: r.maxY - q.y * r.height)
            if i == 0 { p.move(to: at) } else { p.addLine(to: at) }
        }
        if closed, let first = points.first, let last = points.last {
            p.addLine(to: CGPoint(x: r.minX + last.x * r.width, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + first.x * r.width, y: r.maxY))
            p.closeSubpath()
        }
        return p
    }
}

struct TerrainView: View {
    let kind: StageKind
    var body: some View {
        ZStack {
            OutlineShape(points: kind.outline, closed: true).fill(kind.tint.opacity(0.28))
            OutlineShape(points: kind.outline).stroke(kind.tint, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

/// One bar per stage, coloured by terrain; a tap selects it.
struct StageBars: View {
    let stages: [CyclingStage]
    var selected: Int?
    var height: CGFloat = 80
    /// Stages after this one are dimmed.
    var raced: Int = .max
    var onSelect: ((CyclingStage) -> Void)?

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(stages) { s in
                let bar = RoundedRectangle(cornerRadius: 4, style: .continuous)
                bar.fill(LinearGradient(colors: [s.kind.tint, s.kind.tint.opacity(0.45)], startPoint: .top, endPoint: .bottom))
                    .frame(height: height * s.kind.level)
                    .opacity(s.n <= raced || s.n == selected ? 1 : 0.4)
                    .padding(.horizontal, 2)
                    .overlay {
                        if s.n == selected {
                            RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(.white, lineWidth: 2)
                                .padding(.vertical, -4).padding(.horizontal, -1)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: height + 8, alignment: .bottom)
                    .contentShape(Rectangle())
                    .onTapGesture { onSelect?(s) }
                    .accessibilityElement()
                    .accessibilityLabel("Stage \(s.n), \(s.kind.label)")
                    .accessibilityAddTraits(.isButton)
            }
        }
        .allowsHitTesting(onSelect != nil)
    }
}

struct TerrainKey: View {
    var body: some View {
        HStack {
            item("Flat", .flat)
            Spacer(minLength: 4)
            item("Hilly", .hilly)
            Spacer(minLength: 4)
            item("Mountain", .mountain)
            Spacer(minLength: 4)
            item("Time trial", .itt)
        }
    }

    private func item(_ text: String, _ kind: StageKind) -> some View {
        HStack(spacing: 5) {
            Circle().fill(kind.tint).frame(width: 7, height: 7)
            Text(text).font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
        }
        .fixedSize()
    }
}

// MARK: - Rider page cards

/// Career highlights counted from the "Major wins" list of a rider's Wikipedia article.
struct CyclingTrophies {
    struct Monument: Hashable {
        let name: String
        let count: Int
    }
    /// Overall wins by Grand Tour ("giro", "tour", "vuelta").
    var tours: [String: Int] = [:]
    var worlds = 0
    var timeTrialWorlds = 0
    var olympics = 0
    var stageWins = 0
    var monuments: [Monument] = []
    var monumentTotal: Int { monuments.reduce(0) { $0 + $1.count } }
    var isEmpty: Bool { tours.isEmpty && worlds + timeTrialWorlds + olympics + stageWins + monumentTotal == 0 }

    init(_ wins: [(category: String, items: [String])]) {
        let known: [(String, [String])] = [
            ("Milano–Sanremo", ["san remo", "sanremo"]), ("Ronde van Vlaanderen", ["tour of flanders", "ronde van vlaanderen"]),
            ("Paris–Roubaix", ["paris-roubaix"]), ("Liège–Bastogne–Liège", ["liege-bastogne-liege"]),
            ("Il Lombardia", ["lombardia", "lombardy"]),
        ]
        var found: [String: Int] = [:]
        for item in wins.flatMap(\.items) {
            let t = item.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en")).lowercased()
                .replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "’", with: "'")
            let times = max(1, Self.years(t))
            let tour: String? = t.hasPrefix("tour de france") ? "tour" : t.hasPrefix("giro d'italia") ? "giro"
                : t.hasPrefix("vuelta a espana") ? "vuelta" : nil
            if let tour {
                if t.contains("general classification") {
                    tours[tour, default: 0] += times
                } else if t.contains("individual stage") {
                    stageWins += Self.leadingCount(t) ?? times
                }
                continue
            }
            if t.contains("under-23") || t.contains("junior") { continue }
            if t.contains("world") && t.contains("road race") { worlds += times; continue }
            if t.contains("world") && t.contains("time trial") && !t.contains("team") && !t.contains("relay") { timeTrialWorlds += times; continue }
            if t.contains("olympic") && (t.contains("road race") || t.contains("time trial")) { olympics += times; continue }
            if let m = known.first(where: { k in k.1.contains { t.hasPrefix($0) || t.contains($0) } }) { found[m.0, default: 0] += times }
        }
        monuments = known.compactMap { k in found[k.0].map { Monument(name: k.0, count: $0) } }
            .sorted { $0.count > $1.count }
    }

    /// How many years stand in the item: "(2020, 2021, 2024)" -> 3.
    private static func years(_ s: String) -> Int {
        guard let re = try? NSRegularExpression(pattern: #"\b(19|20)\d{2}\b"#) else { return 0 }
        return re.numberOfMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length))
    }

    /// "tour de france: 21 individual stages" -> 21
    private static func leadingCount(_ s: String) -> Int? {
        guard let r = s.range(of: #"\d+ individual stage"#, options: .regularExpression) else { return nil }
        return Int(s[r].prefix { $0.isNumber })
    }
}

struct TrophyCabinet: View {
    let trophies: CyclingTrophies

    private struct Item: Identifiable {
        enum Icon { case jersey(String), rainbow, symbol(String, String) }
        var id: String { label }
        let icon: Icon
        let count: Int
        let label: String
    }

    private var items: [Item] {
        let t = trophies
        let all: [Item] = [
            Item(icon: .jersey("ffd60a"), count: t.tours["tour"] ?? 0, label: "Tour de France"),
            Item(icon: .jersey("f4a6c1"), count: t.tours["giro"] ?? 0, label: "Giro d’Italia"),
            Item(icon: .jersey("ef4444"), count: t.tours["vuelta"] ?? 0, label: "La Vuelta"),
            Item(icon: .rainbow, count: t.worlds, label: "World champion"),
            Item(icon: .symbol("stopwatch.fill", "8ab4ff"), count: t.timeTrialWorlds, label: "Time trial world champion"),
            Item(icon: .symbol("medal.fill", "ffd34d"), count: t.olympics, label: "Olympic gold"),
            Item(icon: .symbol("trophy.fill", "ffd34d"), count: t.monumentTotal, label: "Monuments"),
            Item(icon: .symbol("flag.checkered", "ffffff"), count: t.stageWins, label: "Grand Tour stages"),
        ]
        return all.filter { $0.count > 0 }
    }

    var body: some View {
        if !trophies.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle("Trophy cabinet")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .top), count: min(4, max(3, items.count))), spacing: 14) {
                    ForEach(items) { i in
                        VStack(spacing: 4) {
                            icon(i.icon).frame(height: 36)
                            Text("\(i.count)×").font(.headline.weight(.heavy)).monospacedDigit()
                            Text(i.label).font(.caption2).foregroundStyle(Theme.secondary)
                                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .card()
            if !trophies.monuments.isEmpty {
                let most = CGFloat(trophies.monuments.map(\.count).max() ?? 1)
                VStack(alignment: .leading, spacing: 8) {
                    CardTitle("Monuments")
                    ForEach(trophies.monuments, id: \.self) { m in
                        HStack(spacing: 10) {
                            Text(m.name).font(.subheadline).fixedSize()
                                .frame(width: 168, alignment: .leading)
                            GeometryReader { g in
                                Capsule().fill(Color(hex: Self.barColor(m.name)))
                                    .frame(width: max(8, g.size.width * CGFloat(m.count) / most), height: 9)
                                    .frame(maxHeight: .infinity)
                            }
                            .frame(height: 18)
                            Text("\(m.count)").font(.subheadline.weight(.heavy)).monospacedDigit()
                        }
                    }
                }
                .card()
            }
        }
    }

    private static func barColor(_ name: String) -> String {
        switch name {
        case "Il Lombardia": return "19a58a"
        case "Ronde van Vlaanderen": return "f2c200"
        case "Paris–Roubaix": return "c98a4b"
        case "Milano–Sanremo": return "3b8fe0"
        default: return "e0444e"
        }
    }

    @ViewBuilder private func icon(_ i: Item.Icon) -> some View {
        switch i {
        case .jersey(let hex): JerseyBadge(color: hex, size: 30)
        case .rainbow: RainbowJersey(size: 30)
        case .symbol(let name, let hex): Image(systemName: name).font(.system(size: 26)).foregroundStyle(Color(hex: hex))
        }
    }
}

/// Age, height, weight and rider type in one row.
struct RiderFacts: View {
    let info: [InfoRow]

    var body: some View {
        let facts = Self.facts(info)
        if !facts.isEmpty {
            HStack(alignment: .top, spacing: 6) {
                ForEach(facts, id: \.label) { f in
                    VStack(spacing: 3) {
                        Text(f.value).font(.subheadline.weight(.bold)).multilineTextAlignment(.center)
                            .lineLimit(3).minimumScaleFactor(0.7)
                        Text(f.label).font(.caption2).foregroundStyle(Theme.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .card()
        }
    }

    private static func facts(_ info: [InfoRow]) -> [InfoRow] {
        func value(_ k: String) -> String? { info.first { $0.label == k }?.value }
        var out: [InfoRow] = []
        if let born = value("Born"), let r = born.range(of: #"age\D{0,3}\d+"#, options: .regularExpression) {
            out.append(InfoRow(label: "Age", value: String(born[r].filter { $0.isNumber })))
        }
        if let v = value("Height") { out.append(InfoRow(label: "Height", value: v)) }
        if let v = value("Weight") { out.append(InfoRow(label: "Weight", value: v)) }
        if let v = value("Rider type") { out.append(InfoRow(label: "Type", value: v)) }
        return out
    }
}

// MARK: - Scrolling the page from inside it

private struct ScrollPageKey: EnvironmentKey { static let defaultValue: (String) -> Void = { _ in } }
extension EnvironmentValues {
    /// Scrolls the league page to the view with this id.
    var scrollPageTo: (String) -> Void {
        get { self[ScrollPageKey.self] }
        set { self[ScrollPageKey.self] = newValue }
    }
}
