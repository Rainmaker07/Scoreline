import ActivityKit
import Foundation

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
    /// Kick-off / tip-off time and the period length, so the clock can keep counting
    /// between updates (football: minutes since kick-off).
    var countsUp: Bool = false

    /// Opens the game in the app.
    var deepLink: URL? { URL(string: "scoreline://game/\(leagueId)/\(gameId)") }
}
