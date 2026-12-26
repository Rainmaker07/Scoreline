import Foundation

/// The rows of a table in the league's order.
func sortRows(_ league: League, _ rows: [StandingRow], divisions: Bool) -> [StandingRow] {
    func num(_ r: StandingRow, _ k: String) -> Double { Double(r.stats[k] ?? "") ?? 0 }
    switch league.family {
    case .soccer, .rugby:
        return rows.sorted { (Int($0.stats["rank"] ?? "") ?? 99) < (Int($1.stats["rank"] ?? "") ?? 99) }
    default:
        if league.source.wholeSchedule {
            return rows.sorted { (Int($0.stats["rank"] ?? "") ?? 99) < (Int($1.stats["rank"] ?? "") ?? 99) }
        }
        if !divisions {
            return rows.sorted {
                let a = Int($0.stats["playoffSeed"] ?? "") ?? 0, b = Int($1.stats["playoffSeed"] ?? "") ?? 0
                if a > 0, b > 0, a != b { return a < b }
                if (a > 0) != (b > 0) { return a > 0 }
                return num($0, "winPercent") > num($1, "winPercent")
            }
        }
        return rows.sorted {
            let a = num($0, "winPercent"), b = num($1, "winPercent")
            return a != b ? a > b : num($0, "wins") > num($1, "wins")
        }
    }
}
