import Foundation

/// How players are written where space is short (match events).
enum PlayerNames {
    /// Common Spanish and Latin American surnames (accent-free), used to spot double surnames.
    private static let spanishSurnames: Set<String> = [
        "garcia", "gonzalez", "rodriguez", "fernandez", "lopez", "martinez", "sanchez", "perez", "gomez", "martin", "jimenez", "ruiz",
        "hernandez", "diaz", "moreno", "alvarez", "munoz", "romero", "alonso", "gutierrez", "navarro", "torres", "dominguez", "vazquez",
        "ramos", "gil", "ramirez", "serrano", "blanco", "molina", "morales", "suarez", "ortega", "delgado", "castro", "ortiz", "rubio",
        "marin", "sanz", "nunez", "iglesias", "medina", "garrido", "cortes", "castillo", "santos", "lozano", "guerrero", "cano", "prieto",
        "mendez", "cruz", "calvo", "gallego", "vidal", "leon", "herrera", "marquez", "pena", "flores", "cabrera", "campos", "vega",
        "fuentes", "carrasco", "diez", "reyes", "caballero", "nieto", "aguilar", "pascual", "santana", "herrero", "lorenzo", "montero",
        "hidalgo", "gimenez", "ibanez", "ferrer", "duran", "benitez", "mora", "vicente", "vargas", "arias", "carmona", "crespo", "roman",
        "pastor", "soto", "saez", "velasco", "moya", "soler", "parra", "esteban", "bravo", "gallardo", "rojas", "silva", "mendoza",
        "valdes", "acosta", "aguirre", "maldonado", "salazar", "paz", "rivera", "cardenas", "ponce", "quintero", "cordoba", "barrios",
        "villa", "mesa", "bermudez", "estrada", "robles", "bernal", "rey", "montes", "pineda", "figueroa", "zapata", "carvajal",
    ]

    /// "Jón Dagur Þorsteinsson" → "J. Þorsteinsson": first initial and the surname (with particles such as "van", "de", "El").
    static func eventName(_ full: String) -> String {
        let parts = full.split(separator: " ").map(String.init)
        guard parts.count > 1, let initial = parts.first?.first else { return full }
        let particles: Set<String> = ["van", "von", "de", "der", "den", "da", "di", "del", "della", "dos", "du", "el", "al", "le", "la", "ten", "ter", "bin", "ben", "mac", "mc"]
        var surname = [parts[parts.count - 1]]
        var i = parts.count - 2
        // Spanish and Latin American double surnames ("González López"): keep both when the word before the last is a common surname.
        let keepBoth = (UserDefaults.standard.object(forKey: "spanishSurnames") as? Bool) ?? true
        if keepBoth, i >= 1, spanishSurnames.contains(fold(parts[i])), spanishSurnames.contains(fold(parts[parts.count - 1])) {
            surname.insert(parts[i], at: 0)
            i -= 1
        }
        while i >= 1, particles.contains(parts[i].lowercased()) {
            surname.insert(parts[i], at: 0)
            i -= 1
        }
        return "\(initial). " + surname.joined(separator: " ")
    }

    private static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
    }
}
