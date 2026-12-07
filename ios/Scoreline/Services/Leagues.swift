import Foundation

enum Family: String, CaseIterable {
    case basketball, baseball, soccer, rugby, tennis, cycling, biathlon, motorsport, darts

    var title: String {
        switch self {
        case .basketball: return "Basketball"
        case .baseball: return "Baseball"
        case .soccer: return "Football"
        case .rugby: return "Rugby"
        case .tennis: return "Tennis"
        case .cycling: return "Cycling"
        case .biathlon: return "Biathlon"
        case .motorsport: return "Motorsport"
        case .darts: return "Darts"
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
        case .biathlon: return "figure.skiing.crosscountry"
        case .motorsport: return "flag.checkered"
        case .darts: return "target"
        }
    }
}

/// Where a league's data comes from.
enum Provider: String {
    case espn, bbl, tennis, cycling, openliga, biathlon, f1, darts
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

    var isTeamSport: Bool { ![.tennis, .cycling, .biathlon, .motorsport, .darts].contains(family) }
    /// Knockout cups have rounds instead of a table.
    var isCup: Bool { id == "dfb" || id == "fac" }
    /// UEFA league-phase competitions.
    var isUEFA: Bool { espn?.hasPrefix("soccer/uefa") == true }
    var hasStatLeaders: Bool { provider == .espn || provider == .bbl || provider == .openliga }
    /// National-team competitions (grouped separately in the league menu).
    var isNationalTeams: Bool { ["wc", "euro", "unl", "friendly"].contains(id) }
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
        League(id: "prem", name: "Premiership Rugby", short: "Premiership", family: .rugby, provider: .espn, espn: "rugby/267979",
               // ESPN's only rugby logo is a near-black wordmark; use the Wikipedia crest instead.
               logo: WikiLogo.url(for: "Premiership Rugby"),
               glyph: "football.fill", color: "1d3c34"),
        League(id: "atp", name: "ATP World Tour", short: "ATP", family: .tennis, provider: .tennis, espn: "tennis/atp",
               logo: LogoAssets.atp, glyph: "tennis.racket", color: "1b4d3e"),
        League(id: "cycling", name: "UCI World Tour", short: "UCI World Tour", family: .cycling, provider: .cycling, espn: nil,
               logo: LogoAssets.uciWorldTour, glyph: "bicycle", color: "5a4a00"),
        League(id: "biathlon", name: "IBU World Cup", short: "Biathlon", family: .biathlon, provider: .biathlon, espn: nil,
               logo: WikiLogo.url(for: "Biathlon World Cup"), glyph: "figure.skiing.crosscountry", color: "1d3a5c"),
        League(id: "f1", name: "Formula 1", short: "Formula 1", family: .motorsport, provider: .f1, espn: nil,
               logo: nil, glyph: "flag.checkered", color: "8a0f1c"),
        League(id: "darts", name: "PDC Darts", short: "Darts", family: .darts, provider: .darts, espn: nil,
               logo: nil, glyph: "target", color: "14402a"),
    ]

    static func byId(_ id: String) -> League? { all.first { $0.id == id } }
}
