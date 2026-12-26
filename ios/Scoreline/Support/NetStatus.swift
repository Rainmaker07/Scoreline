import SwiftUI

/// When data last arrived, and whether the last request found no connection.
@MainActor final class NetStatus: ObservableObject {
    static let shared = NetStatus()
    @Published private(set) var offline = false
    @Published private(set) var lastUpdate: Date?

    func received() {
        if offline { offline = false }
        // Once a minute is enough for "updated at" (and doesn't redraw for every request).
        if lastUpdate.map({ Date().timeIntervalSince($0) > 30 }) ?? true { lastUpdate = Date() }
    }

    func lost() { if !offline { offline = true } }
}

/// "Offline" note above the scores.
struct OfflineBanner: View {
    @ObservedObject private var net = NetStatus.shared

    var body: some View {
        if net.offline {
            HStack(spacing: 8) {
                Image(systemName: "wifi.slash")
                Text(net.lastUpdate.map { "Offline. Showing data from \(Fmt.time($0))." } ?? "Offline. Showing saved data.")
                Spacer(minLength: 0)
            }
            .font(.footnote.weight(.semibold))
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }
}

/// "Updated 14:32" under a page.
struct UpdatedLine: View {
    @ObservedObject private var net = NetStatus.shared

    var body: some View {
        if let at = net.lastUpdate {
            Text("Updated \(Fmt.time(at))")
                .font(.caption2)
                .foregroundStyle(Theme.secondary)
                .frame(maxWidth: .infinity)
        }
    }
}
