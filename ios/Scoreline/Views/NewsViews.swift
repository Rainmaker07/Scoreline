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
                    Text((a.isVideo ? "Video · " : "") + p.formatted(.relative(presentation: .named)))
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

    private var leagues: [League] { store.visibleLeagues.filter { $0.provider == .espn } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("News").font(.system(size: 34, weight: .heavy)).padding(.top, 8)
                    chips
                    let shown = filter == "all" ? leagues : leagues.filter { $0.id == filter }
                    Loader(id: "newstab-\(filter)-\(leagues.count)-\(refresh)", load: { await News.feed(shown, perLeague: filter == "all" ? 6 : 25) }) { list in
                        if list.isEmpty {
                            MessageCard(text: "No news right now.", isError: false)
                        } else {
                            VStack(alignment: .leading, spacing: 0) {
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
            .refreshable { refresh += 1 }
            .background(PageBackground(color: "1c2a4a"))
            .toolbar(.hidden, for: .navigationBar)
        }
        .environment(\.pageColor, "1c2a4a")
        .sheet(item: $open) { SafariView(url: $0.url).ignoresSafeArea() }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("all", "All", nil)
                ForEach(leagues) { chip($0.id, $0.short, $0) }
            }
        }
    }

    private func chip(_ id: String, _ title: String, _ league: League?) -> some View {
        Button { withAnimation(.snappy) { filter = id } } label: {
            HStack(spacing: 6) {
                if let league { LeagueIcon(league: league, size: 18) }
                Text(title).font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(filter == id ? Color.white.opacity(0.28) : Color.white.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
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
                    if let p = article.published {
                        Text((article.isVideo ? "Video · " : "") + p.formatted(.relative(presentation: .named)))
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
                    VideoPlayer(player: AVPlayer(url: url))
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
                .overlay(Image(systemName: "play.circle.fill").font(.system(size: 44)).foregroundStyle(.white.opacity(0.9)))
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
                    .overlay(Image(systemName: "play.circle.fill").font(.system(size: 30)).foregroundStyle(.white.opacity(0.9)))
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
