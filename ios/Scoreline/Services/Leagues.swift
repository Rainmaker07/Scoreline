import Foundation

enum Family: String, CaseIterable {
    case basketball, baseball, soccer, rugby, tennis, cycling, motorsport

    var title: String {
        switch self {
        case .basketball: return "Basketball"
        case .baseball: return "Baseball"
        case .soccer: return "Football"
        case .rugby: return "Rugby"
        case .tennis: return "Tennis"
        case .cycling: return "Cycling"
        case .motorsport: return "Motorsport"
        }
    }

    var symbol: String {
        switch self {
        case .basketball: return "basketball.fill"
        case .baseball: return "baseball.fill"
        case .soccer: return "soccerball"
        case .rugby: return "football.fill"
        case .tennis: return "tennisball.fill"
        case .cycling: return "bicycle"
        case .motorsport: return "flag.checkered"
        }
    }
}

/// Where a league's data comes from.
enum Provider: String {
    case espn, bbl, tennis, cycling, openliga, euroleague, apisports, f1
}

struct League: Identifiable, Hashable {
    let id: String
    let name: String
    let short: String
    let family: Family
    let provider: Provider
    /// ESPN path segment, e.g. "basketball/nba"
    let espn: String?
    let logo: URL?
    /// SF Symbol used when there is no logo
    let glyph: String?
    /// Page background tint (hex)
    let color: String

    /// Team pages, follow stars and alerts: not for API-Basketball, which only knows three days.
    var hasTeamPages: Bool { provider != .apisports }
    var isTeamSport: Bool { ![.tennis, .cycling, .motorsport].contains(family) }
    /// Knockout cups have rounds instead of a table.
    var isCup: Bool { id == "dfb" || id == "fac" }
    /// The American order, away team first. Everyone else lists the home team first.
    var awayFirst: Bool { id == "nba" || id == "mlb" }
    /// UEFA league-phase competitions.
    var isUEFA: Bool { espn?.hasPrefix("soccer/uefa") == true }
    var hasStatLeaders: Bool { [.espn, .bbl, .openliga, .euroleague].contains(provider) && id != "fibawc" && !isQualifying }
    /// National-team competitions (grouped separately in the league menu).
    var isNationalTeams: Bool { ["wc", "euro", "unl", "friendly", "afcon", "afconq", "copa", "fibawc"].contains(id) }
    var isQualifying: Bool { id == "afconq" }
    /// Competitions in the same group use the same team ids, so following a team covers all of them.
    var teamGroup: String {
        guard provider == .espn, family == .soccer else { return id }
        return isNationalTeams ? "football-nations" : "football-clubs"
    }
    /// "football-clubs:132": the same for a team in every competition it plays in.
    func teamKey(_ teamId: String) -> String { "\(teamGroup):\(teamId)" }
    /// Level teams are split by their games against each other, not by goal difference.
    var headToHead: Bool { id == "laliga" || id == "seriea" }
    /// No table: friendlies.
    var hasStandings: Bool { id != "friendly" }


    /// Short form for the header pill when the full name doesn't fit.
    var pillShort: String {
        switch id {
        case "epl": return "PL"
        case "ucl": return "UCL"
        case "uel": return "UEL"
        case "uecl": return "UECL"
        case "bl2": return "2. BL"
        case "bbl": return "BBL"
        case "prem": return "PREM"
        case "euro": return "EURO"
        case "unl": return "UNL"
        case "wc": return "WC"
        case "champ": return "CHAMP"
        case "euroleague": return "EL"
        case "eurocup": return "EC"
        case "bcl": return "BCL"
        case "afcon": return "AFCON"
        case "afconq": return "AFCON Q"
        case "copa": return "COPA"
        case "fibawc": return "FIBA WC"
        default: return short
        }
    }

    static let all: [League] = [
        League(id: "nba", name: "NBA", short: "NBA", family: .basketball, provider: .espn, espn: "basketball/nba",
               logo: URL(string: "https://a.espncdn.com/i/teamlogos/leagues/500/nba.png"), glyph: nil, color: "1d428a"),
        League(id: "mlb", name: "MLB", short: "MLB", family: .baseball, provider: .espn, espn: "baseball/mlb",
               logo: URL(string: "https://a.espncdn.com/i/teamlogos/leagues/500/mlb.png"), glyph: nil, color: "0a3161"),
        League(id: "bbl", name: "easyCredit BBL", short: "easyCredit BBL", family: .basketball, provider: .bbl, espn: nil,
               logo: URL(string: "https://upload.wikimedia.org/wikipedia/en/1/17/EasyCredit_BBL_logo.png"),
               glyph: "basketball.fill", color: "e2001a"),
        League(id: "euroleague", name: "EuroLeague", short: "EuroLeague", family: .basketball, provider: .euroleague, espn: nil,
               logo: URL(string: "https://upload.wikimedia.org/wikipedia/commons/thumb/9/90/EuroLeague_logo.svg/330px-EuroLeague_logo.svg.png#mark"),
               glyph: "basketball.fill", color: "c2410c"),
        League(id: "eurocup", name: "EuroCup", short: "EuroCup", family: .basketball, provider: .euroleague, espn: nil,
               logo: WikiLogo.url(for: "EuroCup Basketball"), glyph: "basketball.fill", color: "1e3a8a"),
        League(id: "bcl", name: "Basketball Champions League", short: "BCL", family: .basketball, provider: .apisports, espn: nil,
               logo: WikiLogo.url(for: "Basketball Champions League"), glyph: "basketball.fill", color: "14532d"),
        League(id: "epl", name: "Premier League", short: "Premier League", family: .soccer, provider: .espn, espn: "soccer/eng.1",
               logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/23.png"), glyph: nil, color: "3d195b"),
        League(id: "bl1", name: "Bundesliga", short: "Bundesliga", family: .soccer, provider: .espn, espn: "soccer/ger.1",
               logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500/10.png"), glyph: nil, color: "a3000f"),
        League(id: "bl2", name: "2. Bundesliga", short: "2. Bundesliga", family: .soccer, provider: .espn, espn: "soccer/ger.2",
               logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500/97.png"), glyph: nil, color: "7a1f1f"),
        League(id: "ucl", name: "Champions League", short: "Champions League", family: .soccer, provider: .espn, espn: "soccer/uefa.champions",
               logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/2.png"), glyph: nil, color: "0b1f66"),
        League(id: "uel", name: "Europa League", short: "Europa League", family: .soccer, provider: .espn, espn: "soccer/uefa.europa",
               logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/2310.png"), glyph: nil, color: "a85b00"),
        League(id: "uecl", name: "Conference League", short: "Conference League", family: .soccer, provider: .espn, espn: "soccer/uefa.europa.conf",
               logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/20296.png"), glyph: nil, color: "1f6b3a"),
        League(id: "seriea", name: "Serie A", short: "Serie A", family: .soccer, provider: .espn, espn: "soccer/ita.1",
               logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/12.png"), glyph: nil, color: "0b3a6b"),
        League(id: "laliga", name: "LALIGA", short: "LALIGA", family: .soccer, provider: .espn, espn: "soccer/esp.1",
               logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/15.png"), glyph: nil, color: "8a1c2b"),
        League(id: "ligue1", name: "Ligue 1", short: "Ligue 1", family: .soccer, provider: .espn, espn: "soccer/fra.1",
               logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/9.png"), glyph: nil, color: "1a2a5c"),
        League(id: "bl3", name: "3. Liga", short: "3. Liga", family: .soccer, provider: .openliga, espn: nil,
               logo: WikiLogo.url(for: "3. Liga"), glyph: "soccerball", color: "5c3a12"),
        League(id: "champ", name: "Championship", short: "Championship", family: .soccer, provider: .espn, espn: "soccer/eng.2",
               logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/24.png"), glyph: nil, color: "1f3f5c"),
        League(id: "dfb", name: "DFB-Pokal", short: "DFB-Pokal", family: .soccer, provider: .espn, espn: "soccer/ger.dfb_pokal",
               logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/2061.png"), glyph: nil, color: "2d5a27"),
        League(id: "fac", name: "FA Cup", short: "FA Cup", family: .soccer, provider: .espn, espn: "soccer/eng.fa",
               logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/40.png"), glyph: nil, color: "8a1538"),
        League(id: "wc", name: "FIFA World Cup", short: "World Cup", family: .soccer, provider: .espn, espn: "soccer/fifa.world",
               logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/4.png"), glyph: nil, color: "5b1a2e"),
        League(id: "euro", name: "UEFA European Championship", short: "EURO", family: .soccer, provider: .espn, espn: "soccer/uefa.euro",
               logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/74.png"), glyph: nil, color: "0d2f6b"),
        League(id: "unl", name: "UEFA Nations League", short: "Nations League", family: .soccer, provider: .espn, espn: "soccer/uefa.nations",
               logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/2395.png"), glyph: nil, color: "12305e"),
        League(id: "friendly", name: "International Friendlies", short: "Friendlies", family: .soccer, provider: .espn, espn: "soccer/fifa.friendly",
               logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/53.png"), glyph: nil, color: "2a3a4a"),
        League(id: "afcon", name: "Africa Cup of Nations", short: "Africa Cup", family: .soccer, provider: .espn, espn: "soccer/caf.nations",
               logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/76.png"), glyph: nil, color: "0f5132"),
        League(id: "afconq", name: "Africa Cup Qualifying", short: "AFCON Qualifying", family: .soccer, provider: .espn, espn: "soccer/caf.nations_qual",
               logo: nil, glyph: "soccerball", color: "14432f"),
        League(id: "copa", name: "Copa América", short: "Copa América", family: .soccer, provider: .espn, espn: "soccer/conmebol.america",
               logo: URL(string: "https://a.espncdn.com/i/leaguelogos/soccer/500-dark/83.png"), glyph: nil, color: "0c4a6e"),
        League(id: "fibawc", name: "FIBA World Cup", short: "FIBA World Cup", family: .basketball, provider: .espn, espn: "basketball/fiba",
               logo: URL(string: "https://a.espncdn.com/i/teamlogos/leagues/500-dark/fiba.png"), glyph: nil, color: "4c1d95"),
        League(id: "prem", name: "Premiership Rugby", short: "Premiership", family: .rugby, provider: .espn, espn: "rugby/267979",
               // ESPN's only rugby logo is a near-black wordmark; use the Wikipedia crest instead.
               logo: WikiLogo.url(for: "Premiership Rugby"),
               glyph: "football.fill", color: "1d3c34"),
        League(id: "atp", name: "ATP World Tour", short: "ATP", family: .tennis, provider: .tennis, espn: "tennis/atp",
               logo: LogoAssets.atp, glyph: "tennis.racket", color: "1b4d3e"),
        League(id: "cycling", name: "UCI World Tour", short: "UCI World Tour", family: .cycling, provider: .cycling, espn: nil,
               logo: LogoAssets.uciWorldTour, glyph: "bicycle", color: "123a6b"),
        League(id: "f1", name: "Formula 1", short: "Formula 1", family: .motorsport, provider: .f1, espn: nil,
               logo: nil, glyph: "flag.checkered", color: "8a0f1c"),
    ]

    private static let index: [String: League] = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    static func byId(_ id: String) -> League? { index[id] }
}
