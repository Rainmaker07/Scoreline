#if os(iOS)
import ActivityKit
#endif
import Foundation
import UIKit

#if os(iOS)
/// A live game on the Lock Screen / Dynamic Island. Shared by the app and the
/// widget extension. Designed so a future push server can send the same
/// ContentState over APNs (ActivityKit push updates) without changes.
struct ScoreActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var homeScore: String
        var awayScore: String
        /// Short status: "67'", "Q3 4:12", "HT", "Final"
        var status: String
        /// "pre", "in" or "post"
        var state: String
        /// Latest event, e.g. "⚽ Kane 67'"
        var lastEvent: String?
        /// When this state was made (shown as "updated 8 min ago" once it gets old).
        var updatedAt: Date? = nil
        /// Football: the moment the shown minute was 0 (keeps counting); nil = no live clock.
        var clockStart: Date? = nil
    }

    let gameId: String
    let leagueId: String
    let leagueName: String
    let homeName: String
    let homeAbbr: String
    let homeColor: String
    let awayName: String
    let awayAbbr: String
    let awayColor: String
    let start: Date
    /// Football lists the home team first, US sports the away team.
    let homeFirst: Bool
    /// Small PNG logos (the Live Activity can't download images itself); nil = letter circle.
    var homeLogo: Data? = nil
    var awayLogo: Data? = nil
    /// Full-size logo files in the shared App Group folder (see `SharedStore`); preferred over the small attached PNGs.
    var homeLogoFile: String? = nil
    var awayLogoFile: String? = nil
    /// Kick-off / tip-off time and the period length, so the clock can keep counting
    /// between updates (football: minutes since kick-off).
    var countsUp: Bool = false

    /// Opens the game in the app.
    var deepLink: URL? { URL(string: "scoreline://game/\(leagueId)/\(gameId)") }

    /// The shared full-size logo when it is there, else the small attached one.
    var homeLogoImage: UIImage? { SharedStore.logo(file: homeLogoFile) ?? homeLogo.flatMap { UIImage(data: $0) } }
    var awayLogoImage: UIImage? { SharedStore.logo(file: awayLogoFile) ?? awayLogo.flatMap { UIImage(data: $0) } }
}

#endif

/// Files shared between the app and the Live Activity / widget extension through the App Group.
/// The group id comes from the "AppGroup" key in each target's Info.plist (build setting APP_GROUP).
enum SharedStore {
    static var groupID: String? { Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String }

    static var directory: URL? {
        guard let id = groupID, !id.isEmpty, let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) else { return nil }
        let dir = base.appendingPathComponent("Shared", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Stable file name for a logo URL.
    static func logoName(for url: URL) -> String {
        var h: UInt64 = 14_695_981_039_346_656_037
        for b in url.absoluteString.utf8 { h = (h ^ UInt64(b)) &* 1_099_511_628_211 }
        return String(format: "logo2-%016llx.png", h)
    }

    static func saveLogo(_ data: Data, name: String) -> Bool {
        guard let dir = directory else { return false }
        return (try? data.write(to: dir.appendingPathComponent(name), options: .atomic)) != nil
    }

    static func logo(file: String?) -> UIImage? {
        guard let file, let dir = directory else { return nil }
        return UIImage(contentsOfFile: dir.appendingPathComponent(file).path)
    }
}
