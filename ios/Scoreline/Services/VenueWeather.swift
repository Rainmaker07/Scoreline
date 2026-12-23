import Foundation
import CoreLocation
import WeatherKit

/// Where an outdoor event takes place: a town to look up, or exact coordinates (F1 circuits).
enum WeatherPlace: Hashable {
    case town(String)
    case point(Double, Double)

    /// The venue of an ESPN match; nil indoors and for sports played indoors.
    static func espn(_ league: League, summary: J) -> WeatherPlace? {
        guard [Family.soccer, .rugby, .baseball].contains(league.family) else { return nil }
        let venue = summary["gameInfo"]["venue"]
        guard venue["indoor"].bool != true else { return nil }
        let address = venue["address"]
        guard let city = address["city"].string, !city.isEmpty else { return nil }
        let rest = [address["state"].string, address["country"].string].compactMap { $0 }
        return .town(([city] + rest).filter { !$0.isEmpty }.joined(separator: ", "))
    }

    /// OpenLigaDB rarely names a venue, so 3. Liga home towns are listed here.
    static func thirdLiga(home: String) -> WeatherPlace? {
        let towns: [(String, String)] = [
            ("Saarbrücken", "Saarbrücken"), ("Aachen", "Aachen"), ("Ingolstadt", "Ingolstadt"),
            ("Düsseldorf", "Düsseldorf"), ("Köln", "Köln"), ("Rostock", "Rostock"), ("Regensburg", "Regensburg"),
            ("Duisburg", "Duisburg"), ("Münster", "Münster"), ("Essen", "Essen"), ("Verl", "Verl"),
            ("Großaspach", "Aspach"), ("Meppen", "Meppen"), ("Mannheim", "Mannheim"), ("Wiesbaden", "Wiesbaden"),
            ("Hoffenheim", "Sinsheim"), ("Havelse", "Garbsen"), ("Stuttgart", "Stuttgart"), ("Würzburg", "Würzburg"),
        ]
        guard let town = towns.first(where: { home.contains($0.0) })?.1 else { return nil }
        return .town("\(town), Germany")
    }
}

/// The hourly forecast at a venue from Apple WeatherKit.
@MainActor
enum VenueWeather {
    struct Forecast {
        let symbol: String
        let condition: String
        let temperature: Double
        let feelsLike: Double
        let rainChance: Double
        let wind: Double
    }

    struct Credit {
        let mark: URL?
        let legal: URL
    }

    /// WeatherKit reaches about ten days ahead.
    static let range: TimeInterval = 10 * 86400

    private static var cache: [String: (saved: Date, forecast: Forecast)] = [:]
    private static var savedCredit: Credit?
    private static let townsKey = "weatherTowns"

    static func forecast(_ place: WeatherPlace, at date: Date, maxAge: TimeInterval) async throws -> Forecast {
        let hour = Calendar.current.dateInterval(of: .hour, for: date)?.start ?? date
        let key = "\(place)|\(Int(hour.timeIntervalSince1970))"
        if let hit = cache[key], Date().timeIntervalSince(hit.saved) < maxAge { return hit.forecast }
        let spot = try await location(place)
        let hours = try await WeatherService.shared.weather(
            for: spot, including: .hourly(startDate: hour, endDate: hour.addingTimeInterval(2 * 3600)))
        guard let h = hours.first else { throw FetchError.parse("No forecast for this time") }
        let result = Forecast(symbol: h.symbolName,
                              condition: h.condition.description,
                              temperature: h.temperature.converted(to: .celsius).value,
                              feelsLike: h.apparentTemperature.converted(to: .celsius).value,
                              rainChance: h.precipitationChance,
                              wind: h.wind.speed.converted(to: .kilometersPerHour).value)
        cache[key] = (Date(), result)
        return result
    }

    /// Apple asks for its weather mark and a link to the data sources next to the forecast.
    static func credit() async -> Credit {
        if let savedCredit { return savedCredit }
        if let a = try? await WeatherService.shared.attribution {
            let c = Credit(mark: a.combinedMarkDarkURL, legal: a.legalPageURL)
            savedCredit = c
            return c
        }
        return Credit(mark: nil, legal: URL(string: "https://weatherkit.apple.com/legal-attribution.html")!)
    }

    /// Coordinates of a town, looked up once and kept.
    static func location(_ place: WeatherPlace) async throws -> CLLocation {
        switch place {
        case let .point(lat, lon):
            return CLLocation(latitude: lat, longitude: lon)
        case let .town(name):
            var saved = UserDefaults.standard.dictionary(forKey: townsKey) as? [String: [Double]] ?? [:]
            if let c = saved[name], c.count == 2 { return CLLocation(latitude: c[0], longitude: c[1]) }
            let marks = try await CLGeocoder().geocodeAddressString(name)
            guard let found = marks.first?.location else { throw FetchError.parse("Town not found: \(name)") }
            saved[name] = [found.coordinate.latitude, found.coordinate.longitude]
            UserDefaults.standard.set(saved, forKey: townsKey)
            return found
        }
    }
}
