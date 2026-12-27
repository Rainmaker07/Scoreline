import CryptoKit
import ImageIO
import SwiftUI
import UIKit

/// Image cache for logos, flags and photos.
///
/// Decoded images stay in memory, the downloaded files on disk for 30 days.
/// Repeated requests for the same URL share one download, and a cached image
/// is shown in the same frame (no placeholder flash when scrolling back).
final class ImageStore: @unchecked Sendable {
    static let shared = ImageStore()

    private let memory = NSCache<NSURL, UIImage>()
    private let dir: URL
    private let session: URLSession
    private let inflight = InFlight()
    private let maxAge: TimeInterval = 86_400 * 30
    private let lock = NSLock()
    private var missing = [URL: Date]()   // images the server said don't exist, until the date

    /// UIImage wrapper so it can cross tasks.
    final class Box: @unchecked Sendable {
        let image: UIImage?
        init(_ image: UIImage?) { self.image = image }
    }

    private actor InFlight {
        var tasks: [URL: Task<Box, Never>] = [:]
        func task(_ url: URL, make: @Sendable @escaping () async -> Box) -> Task<Box, Never> {
            if let t = tasks[url] { return t }
            let t = Task { await make() }
            tasks[url] = t
            return t
        }
        func done(_ url: URL) { tasks[url] = nil }
    }

    init() {
        memory.countLimit = 600
        #if os(watchOS)
        memory.totalCostLimit = 8 << 20
        #else
        memory.totalCostLimit = 96 << 20
        #endif
        dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let config = URLSessionConfiguration.default
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.timeoutIntervalForRequest = 12
        config.httpMaximumConnectionsPerHost = 8
        config.httpAdditionalHeaders = ["User-Agent": "Scoreline/1.0 (iOS; personal non-commercial app)"]
        session = URLSession(configuration: config)
    }

    private func file(_ url: URL) -> URL {
        dir.appendingPathComponent(SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined())
    }

    /// True if the server said this image doesn't exist (a 404 is remembered for 10 minutes, other refusals for 1 minute).
    func isMissing(_ url: URL) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let until = missing[url] else { return false }
        if until > Date() { return true }
        missing[url] = nil
        return false
    }
    private func markMissing(_ url: URL, for ttl: TimeInterval = 600) { lock.lock(); missing[url] = Date().addingTimeInterval(ttl); lock.unlock() }

    /// The image if it is already decoded in memory.
    func cached(_ url: URL) -> UIImage? { memory.object(forKey: url as NSURL) }

    /// Memory, then disk, then network. Returns nil if the image can't be loaded.
    func image(_ url: URL) async -> UIImage? {
        if let img = cached(url) { return img }
        if isMissing(url) { return nil }
        let task = await inflight.task(url) { [self] in Box(await self.fetch(url)) }
        let box = await task.value
        await inflight.done(url)
        return box.image
    }

    /// Downloads images ahead of time (e.g. all team logos of a league).
    func prefetch(_ urls: [URL]) {
        Task.detached(priority: .utility) {
            await withTaskGroup(of: Void.self) { group in
                for u in Set(urls) where self.cached(u) == nil {
                    group.addTask { _ = await self.image(u) }
                }
            }
        }
    }

    /// Decodes no larger than needed: logos are shown small (320 px also covers Live Activities),
    /// other pictures at most about a screen wide.
    private func decode(_ data: Data, _ url: URL) -> UIImage? {
        let s = url.absoluteString
        #if os(watchOS)
        let side = 120
        #else
        let side = s.contains("/teamlogos/") || s.contains("/leaguelogos/") ? 320 : 1200
        #endif
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            // "#mark": a wordmark that starts with its symbol; keep only that square (readable when small).
            if url.fragment == "mark", cg.width > cg.height,
               let square = cg.cropping(to: CGRect(x: 0, y: 0, width: cg.height, height: cg.height)) {
                return UIImage(cgImage: square)
            }
            return UIImage(cgImage: cg)
        }
        guard let img = UIImage(data: data) else { return nil }
        #if os(watchOS)
        return img
        #else
        return img.preparingForDisplay() ?? img
        #endif
    }

    private func store(_ img: UIImage, _ url: URL) {
        let cost = Int(img.size.width * img.size.height * img.scale * img.scale * 4)
        memory.setObject(img, forKey: url as NSURL, cost: cost)
    }

    private func fetch(_ url: URL) async -> UIImage? {
        if url.scheme == WikiLogo.scheme {
            guard let real = await WikiLogo.resolve(url), let img = await image(real) else { markMissing(url, for: 60); return nil }
            store(img, url)
            return img
        }
        let f = file(url)
        let attrs = try? FileManager.default.attributesOfItem(atPath: f.path)
        let age = (attrs?[.modificationDate] as? Date).map { Date().timeIntervalSince($0) }
        if let age, age < maxAge, let data = try? Data(contentsOf: f), let img = decode(data, url) {
            store(img, url)
            return img
        }
        // Timeouts, rate limits (429) and server errors are retried; only a real 404 / 410 means "no such image".
        for attempt in 0..<3 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: attempt == 1 ? 600_000_000 : 1_500_000_000) }
            do {
                let (data, response) = try await session.data(from: url)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    let code = http.statusCode
                    if code == 404 || code == 410 { markMissing(url); break }
                    if (400..<500).contains(code) && code != 408 && code != 429 { markMissing(url, for: 60); break }
                    continue
                }
                guard let img = decode(data, url) else { markMissing(url); break }
                try? data.write(to: f, options: .atomic)
                store(img, url)
                return img
            } catch {
                continue
            }
        }
        // Offline: an expired copy is better than nothing.
        if let data = try? Data(contentsOf: f), let img = decode(data, url) {
            store(img, url)
            return img
        }
        return nil
    }

    func clear() {
        memory.removeAllObjects()
        lock.lock(); missing.removeAll(); lock.unlock()
        for f in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] {
            try? FileManager.default.removeItem(at: f)
        }
    }
}

enum CachedImagePhase {
    case empty
    case success(Image)
    case failure
}

/// Drop-in replacement for AsyncImage backed by ImageStore.
struct CachedImage<Content: View>: View {
    let url: URL?
    @ViewBuilder let content: (CachedImagePhase) -> Content

    @State private var loaded: (url: URL, image: UIImage?)?

    init(url: URL?, @ViewBuilder content: @escaping (CachedImagePhase) -> Content) {
        self.url = url
        self.content = content
    }

    private var phase: CachedImagePhase {
        guard let url else { return .failure }
        if let img = ImageStore.shared.cached(url) { return .success(Image(uiImage: img)) }
        if ImageStore.shared.isMissing(url) { return .failure }
        if let loaded, loaded.url == url {
            return loaded.image.map { .success(Image(uiImage: $0)) } ?? .failure
        }
        return .empty
    }

    var body: some View {
        content(phase)
            .task(id: url) {
                guard let url else { return }
                // Another view may have finished this download after this one was drawn with its
                // placeholder: the state must change, or the placeholder stays.
                if let img = ImageStore.shared.cached(url) {
                    if loaded?.url != url || loaded?.image == nil { loaded = (url, img) }
                    return
                }
                var img = await ImageStore.shared.image(url)
                // A transient failure is retried a few times before the view gives up.
                if img == nil && !ImageStore.shared.isMissing(url) {
                    for delay in [3.0, 8.0, 20.0] {
                        try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                        if Task.isCancelled { return }
                        img = await ImageStore.shared.image(url)
                        if img != nil || ImageStore.shared.isMissing(url) { break }
                    }
                }
                if !Task.isCancelled { loaded = (url, img) }
            }
    }
}

extension CachedImage {
    /// Same shape as `AsyncImage(url:content:placeholder:)`.
    init<I: View, P: View>(url: URL?,
                           @ViewBuilder content: @escaping (Image) -> I,
                           @ViewBuilder placeholder: @escaping () -> P) where Content == CachedImageContent<I, P> {
        self.init(url: url) { phase in CachedImageContent(phase: phase, image: content, placeholder: placeholder) }
    }
}

struct CachedImageContent<I: View, P: View>: View {
    let phase: CachedImagePhase
    let image: (Image) -> I
    let placeholder: () -> P

    var body: some View {
        if case .success(let img) = phase { image(img) } else { placeholder() }
    }
}
