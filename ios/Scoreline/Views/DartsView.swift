import SwiftUI

/// Darts: the PDC's major events from Wikipedia; an event opens its draw and results.
struct DartsView: View {
    var refresh = 0

    var body: some View {
        Loader(id: "darts-events-\(refresh)", load: { () async throws -> [Darts.Event] in
            var list = try await Darts.events()
            if let r = await Darts.rankings() { list.append(r) }
            return list
        }) { events in
            VStack(alignment: .leading, spacing: 10) {
                ForEach(events) { e in
                    NavigationLink { DartsEventPage(event: e) } label: { row(e) }.buttonStyle(.plain)
                }
                Text("From Wikipedia (CC BY-SA). No live scores.")
                    .font(.caption2).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
            }
        }
    }

    private func row(_ e: Darts.Event) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "target").font(.title3).frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(e.name).font(.headline).lineLimit(1)
                Text(e.title.hasPrefix("PDC") ? "Current" : String(e.title.prefix(4)))
                    .font(.caption).foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.tertiary)
        }
        .card(padding: 14)
    }
}

struct DartsEventPage: View {
    let event: Darts.Event

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(event.title).font(.system(size: 24, weight: .heavy)).padding(.top, 8)
                ForEach(event.sections) { sec in
                    if !sec.tables.isEmpty || !sec.results.isEmpty {
                        Text(sec.title).font(.title3.weight(.bold)).padding(.horizontal, 4)
                        if !sec.results.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(Array(sec.results.enumerated()), id: \.offset) { _, r in
                                    Text(r).font(.subheadline)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .card()
                        }
                        ForEach(Array(sec.tables.enumerated()), id: \.offset) { _, t in WikiTableCard(table: t) }
                    }
                }
                Text("From Wikipedia (CC BY-SA).").font(.caption2).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(PageBackground())
        .navigationTitle(event.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}
