import SwiftUI
import UIKit

enum Theme {
    static let bg = Color.black
    /// Cards are a darker, see-through version of the page colour behind them (Apple Sports style).
    static let card = Color.black.opacity(0.28)
    static let card2 = Color.white.opacity(0.08)
    static let separator = Color.white.opacity(0.12)
    static let secondary = Color.white.opacity(0.62)
    static let tertiary = Color.white.opacity(0.36)
    static let live = Color(hex: "ff3b30")
    static let win = Color(hex: "30d158")
    static let radius: CGFloat = 22
}

extension Color {
    init(hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: h).scanHexInt64(&v)
        let r, g, b: Double
        if h.count == 6 {
            r = Double((v >> 16) & 0xff) / 255
            g = Double((v >> 8) & 0xff) / 255
            b = Double(v & 0xff) / 255
        } else {
            r = 0.3; g = 0.3; b = 0.3
        }
        self = Color(red: r, green: g, blue: b)
    }

    /// Team colour softened for a dark UI: a little less saturated, never too dark to read
    /// (Apple Sports style). Nil for near-black or near-white colours.
    static func visibleTint(_ hex: String?) -> Color? {
        guard let hex, hex.count >= 6 else { return nil }
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: h).scanHexInt64(&v)
        let r = Double((v >> 16) & 0xff) / 255, g = Double((v >> 8) & 0xff) / 255, b = Double(v & 0xff) / 255
        let lum = 0.299 * r + 0.587 * g + 0.114 * b
        if lum < 0.08 || lum > 0.92 { return nil }
        var hue: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0, a: CGFloat = 0
        UIColor(red: r, green: g, blue: b, alpha: 1).getHue(&hue, saturation: &sat, brightness: &bri, alpha: &a)
        return Color(hue: hue, saturation: sat * 0.82, brightness: max(bri, 0.62))
    }

    /// Team colour that stays readable on the page: tries the main colour, then the
    /// alternate one; too dark is lightened, too close to the page hue falls back to the
    /// other colour or white. Same result everywhere for the same team and page.
    static func teamColor(_ hex: String?, alt: String? = nil, page: String) -> Color {
        func rgb(_ h: String) -> (Double, Double, Double)? {
            let t = h.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            guard t.count == 6 else { return nil }
            var v: UInt64 = 0
            Scanner(string: t).scanHexInt64(&v)
            return (Double((v >> 16) & 0xff) / 255, Double((v >> 8) & 0xff) / 255, Double(v & 0xff) / 255)
        }
        func hsb(_ c: (Double, Double, Double)) -> (CGFloat, CGFloat, CGFloat) {
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            return (h, s, b)
        }
        let pageHSB = rgb(page).map(hsb) ?? (0, 0, 0.2)
        func usable(_ h: String?) -> Color? {
            guard let h, let c = rgb(h) else { return nil }
            let (hue, sat, bri) = hsb(c)
            if sat < 0.15 && bri < 0.35 { return nil }            // near-black
            if sat < 0.12 && bri > 0.9 { return Color.white.opacity(0.92) }
            // Same hue family as a saturated page (red team on the red Bundesliga page): not readable.
            let dh = min(abs(hue - pageHSB.0), 1 - abs(hue - pageHSB.0))
            if sat > 0.35 && pageHSB.1 > 0.35 && dh < 0.06 { return nil }
            return Color(hue: hue, saturation: min(sat, 0.85) * 0.85, brightness: max(bri, 0.78))
        }
        return usable(hex) ?? usable(alt) ?? Color.white.opacity(0.92)
    }

    /// The page colour darkened (bottom of the page gradient).
    static func deep(_ hex: String, _ factor: Double = 0.38) -> Color {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: h).scanHexInt64(&v)
        let r = Double((v >> 16) & 0xff) / 255, g = Double((v >> 8) & 0xff) / 255, b = Double(v & 0xff) / 255
        return Color(red: r * factor, green: g * factor, blue: b * factor)
    }
}

struct CardBackground: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View { modifier(CardBackground(padding: padding)) }
}

struct CardTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.footnote.weight(.bold))
            .foregroundStyle(Theme.secondary)
            .tracking(0.4)
            .padding(.bottom, 6)
    }
}

struct LivePulse: View {
    @State private var on = false
    var body: some View {
        Circle()
            .fill(Theme.live)
            .frame(width: 7, height: 7)
            .opacity(on ? 0.3 : 1)
            .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: on)
            .onAppear { on = true }
    }
}

/// Remote logo with dark-mode preference and a lettered fallback.
struct LogoView: View {
    let url: URL?
    let fallback: String
    var size: CGFloat = 44

    @State private var attempt = 0

    var body: some View {
        let urls = LogoURL.candidates(url)
        Group {
            if attempt < urls.count {
                CachedImage(url: urls[attempt]) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFit()
                    case .failure:
                        Color.clear.onAppear { attempt += 1 }
                    default:
                        // Still loading (or retrying): a soft circle instead of empty space.
                        Circle().fill(Theme.card2.opacity(0.45)).padding(size * 0.08)
                    }
                }
                .id(urls[attempt])
            } else if !fallback.isEmpty {
                ZStack {
                    Circle().fill(Theme.card2)
                    Text(String(fallback.prefix(3)).uppercased())
                        .font(.scaled(size: size * 0.28, weight: .heavy))
                }
            } else {
                Color.clear
            }
        }
        .frame(width: size, height: size)
        .onChange(of: url) { attempt = 0 }
    }
}

extension Font {
    /// Tall condensed numerals, like Apple Sports scores.
    static func score(_ size: CGFloat) -> Font {
        .system(size: size, weight: .bold).width(.condensed)
    }
}

/// Wraps content in a NavigationLink to a team page, with a long-press
/// menu to follow / unfollow the team.
struct TeamLink<Content: View>: View {
    let leagueId: String
    let teamId: String
    let name: String
    let abbr: String
    let logo: URL?
    @ViewBuilder let content: () -> Content
    @EnvironmentObject private var store: AppStore

    var body: some View {
        let fav = Favorite(leagueId: leagueId, entityId: teamId, name: name, abbr: abbr, logo: logo)
        let isFav = store.isFavorite(league: leagueId, id: teamId)
        if League.byId(leagueId)?.hasTeamPages == false {
            content()
        } else {
            link(fav, isFav: isFav)
        }
    }

    private func link(_ fav: Favorite, isFav: Bool) -> some View {
        NavigationLink(value: Route.team(leagueId: leagueId, teamId: teamId)) {
            content()
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                store.toggle(fav)
            } label: {
                Label(isFav ? "Remove from My Teams" : "Add to My Teams", systemImage: isFav ? "star.slash" : "star")
            }
        }
    }
}

struct FavoriteButton: View {
    let favorite: Favorite
    @EnvironmentObject private var store: AppStore

    var body: some View {
        let on = store.stored(favorite) != nil
        Button {
            withAnimation(.snappy) { store.toggle(favorite) }
        } label: {
            Image(systemName: on ? "star.fill" : "star")
                .font(.scaled(size: 15, weight: .bold))
                .foregroundStyle(on ? .yellow : .white)
                .frame(width: 32, height: 32)
                .background(.white.opacity(0.18), in: Circle())
        }
        .buttonStyle(.plain)
    }
}

struct Chip: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .foregroundStyle(selected ? Color.black : Theme.secondary)
                .background(selected ? Color.white : Theme.card, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Horizontal chip row that scrolls edge to edge: chips slide under the screen edge
/// instead of being cut off at the page's 16-pt margin.
struct ChipScroll<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) { content() }
                .padding(.horizontal, 16)
        }
        .padding(.horizontal, -16)
    }
}

/// Light secondary tabs (text with an underline), used under a segmented control
/// so two switches don't stack as heavy bars.
struct TextTabs<Item: Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String

    var body: some View {
        HStack(spacing: 18) {
            ForEach(items, id: \.self) { item in
                let on = item == selection
                Button { withAnimation(.snappy) { selection = item } } label: {
                    VStack(spacing: 4) {
                        Text(title(item))
                            .font(.subheadline.weight(on ? .bold : .medium))
                            .foregroundStyle(on ? Color.white : Theme.secondary)
                        Capsule().fill(on ? Color.white : .clear).frame(height: 2)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
    }
}

struct ChipRow<Item: Hashable>: View {
    let items: [Item]
    let selected: Item?
    let title: (Item) -> String
    let onSelect: (Item) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ChipScroll {
                    ForEach(items, id: \.self) { item in
                        Chip(title: title(item), selected: item == selected) { onSelect(item) }
                            .id(item)
                    }
                }
            .onAppear { if let selected { proxy.scrollTo(selected, anchor: .center) } }
        }
    }
}

struct MessageCard: View {
    let text: String
    var isError = false
    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(isError ? Color.orange : Theme.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(22)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

/// Metric units and the app's dates for ESPN's US-style bio fields.
enum Units {
    /// 6' 8" -> 203 cm (already-metric values are kept).
    static func height(_ s: String?) -> String? {
        guard let s, !s.isEmpty else { return nil }
        let ns = s as NSString
        if let re = try? NSRegularExpression(pattern: #"(\d+)\s*'\s*(\d+)?"#),
           let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) {
            let ft = Double(ns.substring(with: m.range(at: 1))) ?? 0
            let inch = m.range(at: 2).location == NSNotFound ? 0 : Double(ns.substring(with: m.range(at: 2))) ?? 0
            return "\(Int(((ft * 12 + inch) * 2.54).rounded())) cm"
        }
        return s
    }

    /// 203 lbs -> 92 kg
    static func weight(_ s: String?) -> String? {
        guard let s, !s.isEmpty else { return nil }
        if s.lowercased().contains("lb"), let n = Double(s.filter { $0.isNumber || $0 == "." }) {
            return "\(Int((n * 0.45359237).rounded())) kg"
        }
        return s
    }

    /// ESPN "2/11/2001" (US month/day) or "20/4/1997" (day first) -> "11 Feb 2001".
    static func birthDate(_ s: String?, dayFirst: Bool = false) -> String? {
        guard let s, !s.isEmpty else { return nil }
        let parts = s.split(separator: "/").compactMap { Int($0) }
        guard parts.count == 3 else { return s }
        var (m, d) = dayFirst ? (parts[1], parts[0]) : (parts[0], parts[1])
        if m > 12 { swap(&m, &d) }
        guard let date = Calendar.current.date(from: DateComponents(year: parts[2], month: m, day: d)) else { return s }
        return Fmt.dateYear(date)
    }
}


/// The colour of the current page (league or team), handed down to pushed screens.
private struct PageColorKey: EnvironmentKey { static let defaultValue = "1c2a4a" }
extension EnvironmentValues {
    var pageColor: String {
        get { self[PageColorKey.self] }
        set { self[PageColorKey.self] = newValue }
    }
}
