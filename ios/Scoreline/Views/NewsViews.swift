import AVKit
import SafariServices
import SwiftUI

/// Latest headlines; tapping opens the article inside the app.
struct NewsCard: View {
    let league: League
    var teamId: String? = nil
    var title = "News"
    var count = 5
    @State private var open: WebLink?
    @State private var showAll = false

    var body: some View {
        Loader(id: "news-\(league.id)-\(teamId ?? "")", load: { (try? await News.articles(league, teamId: teamId, limit: 15)) ?? [] }) { list in
            if !list.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    CardTitle(title)
                    ForEach(Array(list.prefix(showAll ? 15 : count).enumerated()), id: \.element.id) { i, a in
                        if i > 0 { Divider().overlay(Theme.separator) }
                        Button { open = a.url.map(WebLink.init) } label: { row(a) }.buttonStyle(.plain).disabled(a.url == nil)
                    }
                    if list.count > count {
                        Button(showAll ? "Show less" : "More news") { withAnimation(.snappy) { showAll.toggle() } }
                            .font(.subheadline.weight(.semibold)).padding(.top, 8)
                    }
                }
                .card()
            }
        }
        .sheet(item: $open) { SafariView(url: $0.url).ignoresSafeArea() }
    }

    private func row(_ a: News.Article) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(a.headline).font(.subheadline.weight(.semibold)).lineLimit(3).multilineTextAlignment(.leading)
                if let p = a.published {
                    Text((a.isVideo ? "Video · " : "") + p.formatted(.relative(presentation: .named).locale(Fmt.locale)))
                        .font(.caption).foregroundStyle(Theme.secondary)
                }
            }
            Spacer(minLength: 6)
            if let img = a.image {
                CachedImage(url: img) { $0.resizable().scaledToFill() } placeholder: { Theme.card2 }
                    .frame(width: 92, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}

/// The News tab: headlines of every league you follow, with a league filter.
struct NewsTab: View {
    @EnvironmentObject private var store: AppStore
    @State private var filter = "all"
    @State private var refresh = 0
    @State private var open: WebLink?
    @State private var editing = false

    /// Followed leagues that have news and were not switched off for the News tab.
    private var leagues: [League] { store.visibleLeagues.filter { News.hasNews($0) && !store.newsHidden.contains($0.id) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("News").font(.scaled(size: 34, weight: .heavy))
                        Spacer()
                        Button { editing = true } label: {
                            Image(systemName: "slider.horizontal.3").font(.scaled(size: 17, weight: .semibold))
                                .frame(width: 38, height: 38).background(.white.opacity(0.12), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 8)
                    let active = leagues.contains { $0.id == filter } ? filter : "all"
                    chips(active)
                    let shown = active == "all" ? leagues : leagues.filter { $0.id == active }
                    Loader(id: "newstab-\(active)-\(leagues.map(\.id).joined(separator: ","))", load: { await News.feed(shown, perLeague: active == "all" ? 6 : 25) }) { list in
                        if list.isEmpty {
                            MessageCard(text: "No news right now.", isError: false)
                        } else {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(list.prefix(80).enumerated()), id: \.element.id) { i, a in
                                    if i > 0 { Divider().overlay(Theme.separator) }
                                    Button { open = a.url.map(WebLink.init) } label: { NewsRow(article: a) }
                                        .buttonStyle(.plain).disabled(a.url == nil)
                                }
                            }
                            .card()
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
            .refreshable { await Refreshing.run { refresh += 1 } }
            .environment(\.refreshTick, refresh)
            .background(PageBackground(color: "1c2a4a"))
            .toolbar(.hidden, for: .navigationBar)
        }
        .environment(\.pageColor, "1c2a4a")
        .sheet(item: $open) { SafariView(url: $0.url).ignoresSafeArea() }
        .sheet(isPresented: $editing) { NewsSourcesView().environmentObject(store) }
    }

    private func chips(_ active: String) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("all", "All", nil, on: active == "all")
                ForEach(leagues) { chip($0.id, $0.short, $0, on: active == $0.id) }
            }
        }
    }

    private func chip(_ id: String, _ title: String, _ league: League?, on: Bool) -> some View {
        Button { withAnimation(.snappy) { filter = id } } label: {
            HStack(spacing: 6) {
                if let league { LeagueIcon(league: league, size: 18) }
                Text(title).font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(on ? Color.white.opacity(0.28) : Color.white.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Which leagues appear in the News tab.
struct NewsSourcesView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.visibleLeagues.filter { News.hasNews($0) }) { l in
                        Toggle(isOn: Binding(
                            get: { !store.newsHidden.contains(l.id) },
                            set: { on in if on { store.newsHidden.remove(l.id) } else { store.newsHidden.insert(l.id) } }
                        )) {
                            HStack(spacing: 12) {
                                LeagueIcon(league: l, size: 26)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(l.name)
                                    if let note = News.languageNote(l) {
                                        Text("\(note)-language source").font(.caption).foregroundStyle(Theme.secondary)
                                    }
                                }
                            }
                        }
                        .tint(.green)
                    }
                } footer: {
                    Text("Only leagues you follow are listed. Tennis, cycling, 3. Liga and the BBL come from public news feeds; the rest from ESPN.")
                }
            }
            .navigationTitle("News sources")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// One headline: league and age under the title, picture on the right.
struct NewsRow: View {
    let article: News.Article

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(article.headline).font(.subheadline.weight(.semibold)).lineLimit(3).multilineTextAlignment(.leading)
                HStack(spacing: 4) {
                    if let l = League.byId(article.leagueId) { Text(l.name).fontWeight(.semibold) }
                    if !article.source.isEmpty { Text("· \(article.source) ·") }
                    if let p = article.published {
                        Text((article.isVideo ? "Video · " : "") + p.formatted(.relative(presentation: .named).locale(Fmt.locale)))
                    }
                }
                .font(.caption).foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 6)
            if let img = article.image {
                CachedImage(url: img) { $0.resizable().scaledToFill() } placeholder: { Theme.card2 }
                    .frame(width: 92, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}

struct WebLink: Identifiable { let url: URL; var id: String { url.absoluteString } }

struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ vc: SFSafariViewController, context: Context) {}
}

/// One clip. The player is made once, so a redraw doesn't start the video again.
private struct ClipPlayer: View {
    let url: URL
    @State private var player: AVPlayer?

    var body: some View {
        VideoPlayer(player: player)
            .onAppear {
                if player == nil { player = AVPlayer(url: url) }
                player?.play()
            }
            .onDisappear { player?.pause() }
    }
}

/// Game highlights: thumbnails in a row, played in the app.
struct HighlightsCard: View {
    let videos: [News.Video]
    @State private var playing: News.Video?

    var body: some View {
        if !videos.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle("Recap")
                if videos.count == 1, let v = videos.first {
                    // One recap: the clip fills the card.
                    Button { playing = v } label: { wideTile(v) }.buttonStyle(.plain)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(videos) { v in
                                Button { playing = v } label: { tile(v) }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .card()
            .sheet(item: $playing) { v in
                if let url = v.stream {
                    ClipPlayer(url: url)
                        .ignoresSafeArea()
                        .presentationBackground(.black)
                }
            }
        }
    }

    private func wideTile(_ v: News.Video) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .overlay {
                    CachedImage(url: v.thumbnail) { $0.resizable().scaledToFill() } placeholder: { Theme.card2 }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(Image(systemName: "play.circle.fill").font(.scaled(size: 44)).foregroundStyle(.white.opacity(0.9)))
                .overlay(alignment: .bottomTrailing) {
                    if let s = v.seconds, s > 0 {
                        Text(String(format: "%d:%02d", s / 60, s % 60)).font(.caption.weight(.bold)).monospacedDigit()
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(.black.opacity(0.6), in: Capsule()).padding(8)
                    }
                }
            Text(v.title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
        }
    }

    private func tile(_ v: News.Video) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                CachedImage(url: v.thumbnail) { $0.resizable().scaledToFill() } placeholder: { Theme.card2 }
                    .frame(width: 180, height: 101)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(Image(systemName: "play.circle.fill").font(.scaled(size: 30)).foregroundStyle(.white.opacity(0.9)))
                if let s = v.seconds, s > 0 {
                    Text(String(format: "%d:%02d", s / 60, s % 60)).font(.caption2.weight(.bold)).monospacedDigit()
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(.black.opacity(0.6), in: Capsule()).padding(6)
                }
            }
            Text(v.title).font(.caption.weight(.semibold)).lineLimit(2).frame(width: 180, alignment: .leading)
        }
    }
}
