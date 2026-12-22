import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ScorelineWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ScoreLiveActivity()
        FavouritesWidget()
    }
}

private extension Color {
    init(hexString: String) {
        var v: UInt64 = 0
        Scanner(string: hexString.trimmingCharacters(in: CharacterSet(charactersIn: "#"))).scanHexInt64(&v)
        self = hexString.count >= 6
            ? Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
            : Color.gray
    }
}

struct ScoreLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ScoreActivityAttributes.self) { context in
            ActivityScore(attributes: context.attributes, state: context.state, stale: context.isStale)
                .activityBackgroundTint(Color.black.opacity(0.6))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(context.attributes.deepLink)
        } dynamicIsland: { context in
            let a = context.attributes, s = context.state
            let left = a.homeFirst ? (a.homeAbbr, s.homeScore) : (a.awayAbbr, s.awayScore)
            let right = a.homeFirst ? (a.awayAbbr, s.awayScore) : (a.homeAbbr, s.homeScore)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(left.0).font(.headline)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(right.0).font(.headline)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text("\(left.1) – \(right.1)").font(.title2.weight(.heavy)).monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(s.lastEvent ?? s.status).font(.caption).foregroundStyle(.secondary)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    if let img = a.homeFirst ? a.homeLogoImage : a.awayLogoImage {
                        Image(uiImage: img).resizable().scaledToFit().frame(width: 18, height: 18)
                    }
                    Text(left.1).font(.caption.weight(.bold)).monospacedDigit()
                }
            } compactTrailing: {
                HStack(spacing: 4) {
                    Text(right.1).font(.caption.weight(.bold)).monospacedDigit()
                    if let img = a.homeFirst ? a.awayLogoImage : a.homeLogoImage {
                        Image(uiImage: img).resizable().scaledToFit().frame(width: 18, height: 18)
                    }
                }
            } minimal: {
                Text("\(left.1)-\(right.1)").font(.caption2.weight(.bold)).monospacedDigit()
            }
            .widgetURL(a.deepLink)
        }
        .withWatchLayout()
    }
}

private extension WidgetConfiguration {
    /// iOS 18 also shows Live Activities in the Smart Stack of a paired watch: use our own layout there.
    func withWatchLayout() -> some WidgetConfiguration {
        if #available(iOS 18.0, *) {
            return self.supplementalActivityFamilies([.small])
        } else {
            return self
        }
    }
}

private struct ActivityScore: View {
    let attributes: ScoreActivityAttributes
    let state: ScoreActivityAttributes.ContentState
    let stale: Bool

    var body: some View {
        if #available(iOS 18.0, *) {
            FamilyScore(attributes: attributes, state: state, stale: stale)
        } else {
            LockScreenScore(attributes: attributes, state: state, stale: stale)
        }
    }
}

@available(iOS 18.0, *)
private struct FamilyScore: View {
    @Environment(\.activityFamily) private var family
    let attributes: ScoreActivityAttributes
    let state: ScoreActivityAttributes.ContentState
    let stale: Bool

    var body: some View {
        if family == .small {
            WatchScore(attributes: attributes, state: state)
        } else {
            LockScreenScore(attributes: attributes, state: state, stale: stale)
        }
    }
}

/// The Live Activity on the watch: two logos, the score and the clock.
private struct WatchScore: View {
    let attributes: ScoreActivityAttributes
    let state: ScoreActivityAttributes.ContentState

    var body: some View {
        let a = attributes
        let homeFirst = a.homeFirst
        VStack(spacing: 2) {
            HStack(spacing: 6) {
                logo(homeFirst ? a.homeLogoImage : a.awayLogoImage, homeFirst ? a.homeAbbr : a.awayAbbr)
                Spacer(minLength: 0)
                if state.state == "pre" {
                    Text(a.start, style: .time).font(.title3.weight(.bold))
                } else {
                    Text("\(homeFirst ? state.homeScore : state.awayScore)–\(homeFirst ? state.awayScore : state.homeScore)")
                        .font(.title2.weight(.heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                }
                Spacer(minLength: 0)
                logo(homeFirst ? a.awayLogoImage : a.homeLogoImage, homeFirst ? a.awayAbbr : a.homeAbbr)
            }
            HStack(spacing: 4) {
                if state.state == "in" { Circle().fill(.red).frame(width: 5, height: 5) }
                Text(state.state == "pre" ? a.leagueName : state.status)
                    .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .foregroundStyle(.white)
        .padding(8)
    }

    @ViewBuilder private func logo(_ image: UIImage?, _ abbr: String) -> some View {
        if let image {
            Image(uiImage: image).resizable().scaledToFit().frame(width: 32, height: 32)
        } else {
            Text(abbr).font(.caption.weight(.heavy)).frame(width: 32, height: 32)
        }
    }
}

private struct LockScreenScore: View {
    let attributes: ScoreActivityAttributes
    let state: ScoreActivityAttributes.ContentState
    var stale = false

    var body: some View {
        let a = attributes
        let left = a.homeFirst ? (a.homeName, a.homeAbbr, a.homeColor, state.homeScore, a.homeLogoImage) : (a.awayName, a.awayAbbr, a.awayColor, state.awayScore, a.awayLogoImage)
        let right = a.homeFirst ? (a.awayName, a.awayAbbr, a.awayColor, state.awayScore, a.awayLogoImage) : (a.homeName, a.homeAbbr, a.homeColor, state.homeScore, a.homeLogoImage)
        let (lc, rc) = GlassTone.pair(left.2, right.2)
        VStack(spacing: 6) {
            Text(a.leagueName).font(.subheadline.weight(.bold)).foregroundStyle(.white.opacity(0.7))
            HStack(alignment: .top, spacing: 0) {
                team(left.0, left.1, lc, left.4)
                if state.state != "pre" {
                    Text(left.3).font(.system(size: 54, weight: .heavy).width(.condensed)).monospacedDigit().foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.6).frame(minWidth: 40)
                }
                Spacer(minLength: 4)
                centre.padding(.top, 14)
                Spacer(minLength: 4)
                if state.state != "pre" {
                    Text(right.3).font(.system(size: 54, weight: .heavy).width(.condensed)).monospacedDigit().foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.6).frame(minWidth: 40)
                }
                team(right.0, right.1, rc, right.4)
            }
            if let e = state.lastEvent, !e.isEmpty {
                Text(e).font(.callout).foregroundStyle(.white.opacity(0.9)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            }
            if stale || (state.state == "in" && (state.updatedAt.map { Date().timeIntervalSince($0) > 300 } ?? false)), let u = state.updatedAt {
                Text("Updated \(u, style: .relative) ago · open Scoreline to refresh")
                    .font(.caption2).foregroundStyle(.white.opacity(0.55))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background { glass(lc, rc) }
    }

    /// Team colours fading into each other behind frosted, milky glass.
    private func glass(_ l: Color, _ r: Color) -> some View {
        ZStack {
            LinearGradient(colors: [l.opacity(0.9), r.opacity(0.9)], startPoint: .leading, endPoint: .trailing)
            RadialGradient(colors: [l.opacity(0.55), .clear], center: .leading, startRadius: 0, endRadius: 190)
            RadialGradient(colors: [r.opacity(0.55), .clear], center: .trailing, startRadius: 0, endRadius: 190)
            // Milky glass: a pale veil, lighter at the top, with a thin bright rim.
            LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.06), .black.opacity(0.10)], startPoint: .top, endPoint: .bottom)
            RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 1)
        }
    }

    @ViewBuilder private var centre: some View {
        HStack(spacing: 4) {
            if state.state == "in" { Circle().fill(.red).frame(width: 6, height: 6) }
            if state.state == "in", let start = state.clockStart {
                // Football minute keeps counting between updates.
                Text(timerInterval: start...Date.distantFuture, countsDown: false)
                    .monospacedDigit().frame(maxWidth: 70)
            } else {
                Text(state.state == "pre" ? attributes.start.formatted(date: .omitted, time: .shortened) : state.status)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .font(.title3.weight(.bold))
        .foregroundStyle(.white)
    }

    private func team(_ name: String, _ abbr: String, _ tone: Color, _ logo: UIImage?) -> some View {
        VStack(spacing: 4) {
            if let img = logo {
                Image(uiImage: img).resizable().scaledToFit().frame(width: 62, height: 62)
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
            } else {
                Text(abbr)
                    .font(.system(size: 16, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 62, height: 62)
                    .background(tone, in: Circle())
            }
            ViewThatFits(in: .horizontal) {
                Text(name).font(.subheadline.weight(.bold)).lineLimit(1)
                Text(abbr).font(.subheadline.weight(.bold)).lineLimit(1)
            }
            .foregroundStyle(GlassTone.label(tone))
            .frame(maxWidth: 84)
        }
        .frame(width: 84)
    }
}

/// Readable team colours for the glass background and labels.
private enum GlassTone {
    private static func hsb(_ hex: String) -> (h: CGFloat, s: CGFloat, b: CGFloat)? {
        let t = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard t.count >= 6 else { return nil }
        var v: UInt64 = 0
        Scanner(string: t).scanHexInt64(&v)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
            .getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (h, s, b)
    }

    /// One colour for the background: near-black and near-white club colours become a calm slate.
    private static func tone(_ hex: String) -> (h: CGFloat, s: CGFloat, b: CGFloat) {
        guard let c = hsb(hex), !(c.s < 0.15) else { return (0.6, 0.25, 0.42) }
        return (c.h, min(c.s, 0.85), min(max(c.b, 0.5), 0.85))
    }

    /// Both colours; when they are nearly the same hue the right one turns slate so the fade stays visible.
    static func pair(_ left: String, _ right: String) -> (Color, Color) {
        let l = tone(left)
        var r = tone(right)
        let dh = min(abs(l.h - r.h), 1 - abs(l.h - r.h))
        if dh < 0.06 { r = (0.6, 0.25, 0.42) }
        return (Color(hue: l.h, saturation: l.s, brightness: l.b), Color(hue: r.h, saturation: r.s, brightness: r.b))
    }

    /// A lighter version of the colour for text on the glass.
    static func label(_ c: Color) -> Color {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: h, saturation: s * 0.45, brightness: 1)
    }
}
