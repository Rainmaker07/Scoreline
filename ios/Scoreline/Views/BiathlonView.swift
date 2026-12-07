import SwiftUI

/// Biathlon: the World Cup season tables from Wikipedia (calendar, results, standings).
struct BiathlonView: View {
    var refresh = 0

    var body: some View {
        Loader(id: "biathlon-wiki-\(refresh)", load: { try await Biathlon.wikiSections() }) { sections in
            VStack(alignment: .leading, spacing: 12) {
                ForEach(sections) { sec in
                    if !sec.tables.isEmpty {
                        Text(sec.title).font(.title3.weight(.bold)).padding(.horizontal, 4)
                        ForEach(Array(sec.tables.enumerated()), id: \.offset) { _, t in WikiTableCard(table: t) }
                    }
                }
                Text("From Wikipedia (CC BY-SA). No live results.")
                    .font(.caption2).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
            }
        }
    }
}
