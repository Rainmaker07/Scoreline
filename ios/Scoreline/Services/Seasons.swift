import Foundation

/// Tournaments that are only played now and then: out of the menu and Home between editions.
extension League {
    /// The known editions (first and last match day).
    private var editions: [(String, String)] {
        switch id {
        case "wc": return [("2030-06-08", "2030-07-21")]
        case "euro": return [("2028-06-09", "2028-07-09")]
        case "copa": return [("2028-06-09", "2028-07-09")]
        case "afcon": return [("2027-06-19", "2027-07-17")]
        case "afconq": return [("2027-03-22", "2027-03-30")]
        case "fibawc": return [("2027-08-27", "2027-09-12")]
        default: return []
        }
    }

    private static func day(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: s)
    }

    /// The first day of the next edition, when it is still more than 45 days away (or nil: show the league).
    func nextEdition(after now: Date = Date()) -> Date? {
        var next: Date?
        for (from, to) in editions {
            guard let start = Self.day(from), let end = Self.day(to) else { continue }
            if now >= start.addingTimeInterval(-45 * 86_400) && now <= end.addingTimeInterval(21 * 86_400) { return nil }
            if start > now && (next == nil || start < next!) { next = start }
        }
        return next
    }
}
