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
                CardTitle("Highlights")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(videos) { v in
                            Button { playing = v } label: { tile(v) }.buttonStyle(.plain)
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
