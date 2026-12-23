import SwiftUI

/// The forecast at the venue: at the start time before an event, for the current hour while it runs.
/// Shows nothing when there is no forecast (too far ahead, offline, WeatherKit not available).
struct WeatherCard: View {
    let place: WeatherPlace
    let start: Date
    let live: Bool
    /// "At kick-off", "At race start"; replaced by "Now" while live.
    let label: String
    /// The spacing of the surrounding stack, taken back while the card is empty.
    var spacing: CGFloat = 14

    @State private var forecast: VenueWeather.Forecast?
    @State private var credit: VenueWeather.Credit?

    var body: some View {
        VStack(spacing: 0) {
            if let f = forecast { card(f) }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, forecast == nil ? -spacing : 0)
        .task(id: "\(place)|\(start.timeIntervalSince1970)|\(live)") {
            while !Task.isCancelled {
                // A delayed start uses the current hour.
                let when = live ? Date() : max(start, Date())
                if let f = try? await VenueWeather.forecast(place, at: when, maxAge: live ? 600 : 1800) {
                    credit = await VenueWeather.credit()
                    forecast = f
                }
                try? await Task.sleep(for: .seconds(600))
            }
        }
    }

    private func card(_ f: VenueWeather.Forecast) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(live ? "Weather now" : "Weather \(label.lowercased())")
            HStack(spacing: 12) {
                Image(systemName: f.symbol)
                    .symbolVariant(.fill)
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 30))
                    .frame(width: 40)
                Text("\(Int(f.temperature.rounded()))°")
                    .font(.system(size: 30, weight: .bold))
                    .monospacedDigit()
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.condition).font(.subheadline.weight(.semibold))
                    Text("Feels like \(Int(f.feelsLike.rounded()))°").font(.caption).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 4) {
                    Label("\(Int((f.rainChance * 100).rounded())) %", systemImage: "drop.fill")
                    Label("\(Int(f.wind.rounded())) km/h", systemImage: "wind")
                }
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .fixedSize()
            }
            if let credit {
                Link(destination: credit.legal) {
                    HStack(spacing: 6) {
                        if let mark = credit.mark {
                            AsyncImage(url: mark) { $0.resizable().scaledToFit() } placeholder: { Text("Apple Weather") }
                                .frame(height: 11)
                        } else {
                            Text("Apple Weather")
                        }
                        Text("Data sources").underline()
                    }
                    .font(.caption2)
                    .foregroundStyle(Theme.tertiary)
                }
            }
        }
        .card()
    }
}
