import Foundation

/// A team (or tennis player / rider) the user follows.
struct Favorite: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case team, tennisPlayer, rider }

    var kind: Kind = .team
    let leagueId: String
    let entityId: String
    var name: String
    var abbr: String
    var logo: URL?

    var id: String { "\(kind.rawValue):\(leagueId):\(entityId)" }
    var league: League? { League.byId(leagueId) }
    /// One key per team across competitions (see `League.teamGroup`).
    var teamKey: String { league?.teamKey(entityId) ?? "\(leagueId):\(entityId)" }
}
