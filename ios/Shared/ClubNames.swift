import Foundation

/// Club names as the clubs themselves write them (no English translations), proper short
/// names (never a leftover fragment like "Karlsruher"), and 3-letter codes.
enum ClubNames {
    /// ESPN name (full or short) -> (full name, short name).
    static let names: [String: (full: String, short: String)] = [
        // Germany
        "Bayern Munich": ("FC Bayern München", "Bayern München"),
        "FC Cologne": ("1. FC Köln", "1. FC Köln"),
        "Cologne": ("1. FC Köln", "1. FC Köln"),
        "VfL Osnabruck": ("VfL Osnabrück", "Osnabrück"),
        "Osnabruck": ("VfL Osnabrück", "Osnabrück"),
        "Karlsruher SC": ("Karlsruher SC", "Karlsruher SC"),
        "Karlsruher": ("Karlsruher SC", "Karlsruher SC"),
        "TSV 1860 Munich": ("TSV 1860 München", "1860 München"),
        "1860 Munich": ("TSV 1860 München", "1860 München"),
        "Hamburg SV": ("Hamburger SV", "Hamburger SV"),
        "Hertha Berlin": ("Hertha BSC", "Hertha BSC"),
        "SpVgg Greuther Fürth": ("SpVgg Greuther Fürth", "Greuther Fürth"),
        "Greuther Furth": ("SpVgg Greuther Fürth", "Greuther Fürth"),
        "Würzburger Kickers": ("Würzburger Kickers", "Würzburger Kickers"),
        "Würzburger K": ("Würzburger Kickers", "Würzburger Kickers"),
        "Hallescher FC": ("Hallescher FC", "Hallescher FC"),
        "Hallescher": ("Hallescher FC", "Hallescher FC"),
        "Lüneburger SK Hansa": ("Lüneburger SK Hansa", "Lüneburger SK"),
        "Lüneburger": ("Lüneburger SK Hansa", "Lüneburger SK"),
        "TSV Eintracht Braunschweig": ("Eintracht Braunschweig", "Braunschweig"),
        "Dynamo Dresden": ("Dynamo Dresden", "Dynamo Dresden"),
        "SV Waldhof Mannheim": ("SV Waldhof Mannheim", "Waldhof Mannheim"),
        "Westfalia Rhynern": ("Westfalia Rhynern", "Westfalia Rhynern"),
        // Abroad: the clubs' own names
        "Slavia Prague": ("SK Slavia Praha", "Slavia Praha"),
        "Sparta Prague": ("AC Sparta Praha", "Sparta Praha"),
        "Viktoria Plzen": ("FC Viktoria Plzeň", "Viktoria Plzeň"),
        "Internazionale": ("Inter", "Inter"),
        "Inter Milan": ("Inter", "Inter"),
        "Red Star Belgrade": ("Crvena zvezda", "Crvena zvezda"),
        "Red Star": ("Crvena zvezda", "Crvena zvezda"),
        "Besiktas": ("Beşiktaş", "Beşiktaş"),
        "Fenerbahce": ("Fenerbahçe", "Fenerbahçe"),
        "Ferencvaros": ("Ferencváros", "Ferencváros"),
        "Bodo/Glimt": ("Bodø/Glimt", "Bodø/Glimt"),
        "Lillestrom": ("Lillestrøm", "Lillestrøm"),
        "Olympiacos": ("Olympiakos", "Olympiakos"),
        "Jagiellonia Bialystok": ("Jagiellonia Białystok", "Jagiellonia"),
        "Lech Poznan": ("Lech Poznań", "Lech Poznań"),
        "Kauno Zalgiris": ("Kauno Žalgiris", "Kauno Žalgiris"),
        "Union St.-Gilloise": ("Union Saint-Gilloise", "Union SG"),
        "Hapoel Be'er": ("Hapoel Be'er Sheva", "Hapoel Be'er Sheva"),
        "Atlético Madrid": ("Atlético de Madrid", "Atlético"),
        "Atletico Madrid": ("Atlético de Madrid", "Atlético"),
        "Shakhtar Donetsk": ("Shakhtar Donetsk", "Shakhtar"),
        "Crystal Palace": ("Crystal Palace", "Crystal Palace"),
        "C Palace": ("Crystal Palace", "Crystal Palace"),
        "Slovan Bratislava": ("ŠK Slovan Bratislava", "Slovan Bratislava"),
        "S Bratislava": ("ŠK Slovan Bratislava", "Slovan Bratislava"),
        "AS Roma": ("AS Roma", "Roma"),
    ]

    /// Codes where the first three letters would be misleading.
    static let codes: [String: String] = [
        "FC Cologne": "KÖL", "Bayern Munich": "FCB", "Slavia Prague": "SLA", "Sparta Prague": "SPA",
        "Internazionale": "INT", "Red Star Belgrade": "CZV", "AS Roma": "ROM", "Lille": "LIL", "Lyon": "OL",
        "Bodo/Glimt": "BOD", "Olympiacos": "OLY", "Besiktas": "BJK", "Fenerbahce": "FEN",
    ]

    /// (name, short, code) for a club as ESPN sends it.
    static func fix(name: String, short: String, abbr: String) -> (name: String, short: String, abbr: String) {
        let hit = names[name] ?? names[short]
        let code: String = {
            if let c = codes[name] { return c }
            let letters = abbr.filter { $0.isLetter || $0.isNumber }
            return letters.count > 3 ? String(letters.prefix(3)).uppercased() : abbr
        }()
        return (hit?.full ?? name, hit?.short ?? short.trimmingCharacters(in: .whitespaces), code)
    }

    /// True if a short name looks like a fragment ("Karlsruher", "Würzburger K").
    static func looksCut(_ short: String) -> Bool {
        let last = short.split(separator: " ").last.map(String.init) ?? short
        return short.hasSuffix("er") && !short.contains(" ") && short.count > 6
            || (last.count == 1 && last.first?.isUppercase == true)
    }
}
