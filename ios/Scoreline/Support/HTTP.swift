import CryptoKit
import Foundation

enum FetchError: LocalizedError {
    case status(Int)
    case parse(String)

    var errorDescription: String? {
        switch self {
        case .status(let c): return "Server returned \(c)"
        case .parse(let m): return m
        }
    }
}

/// Fetches URLs with a two-level cache (memory + disk).
///
/// - `maxAge`: how long a cached copy counts as fresh.
/// - `notBefore`: a copy saved before this moment doesn't count, however young. For
///   events that have finished: a copy fetched while they ran must not be kept.
/// - `permanent`: store in Application Support instead of Caches, so iOS never
///   purges it (used for finished cycling races, which never change again).
///
/// If the network fails, any cached copy is returned regardless of age, so the
/// app keeps working offline.
actor HTTP {
    static let shared = HTTP()

    /// Set while a page first shows what is already saved: any stored copy counts, however old,
    /// and nothing is downloaded (see `Loader.savedFirst`).
    @TaskLocal static var savedOnly = false

    private let session: URLSession
    private var memory: [String: (date: Date, data: Data)] = [:]
    private var memoryBytes = 0
    /// Short-lived copies older than this are fetched again (set by pull-to-refresh).
    private var staleBefore = Date.distantPast

    func requireFresh() { staleBefore = Date() }
    #if os(watchOS)
    private let memoryLimit = 6 << 20
    #else
    private let memoryLimit = 48 << 20
    #endif
    private var inflight: [String: Task<Data, Error>] = [:]
    private let cacheDir: URL
    private let permanentDir: URL

    init() {
        let config = URLSessionConfiguration.default
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 20
        config.httpAdditionalHeaders = [
            "User-Agent": "Scoreline/1.0 (iOS; personal non-commercial app)",
        ]
        session = URLSession(configuration: config)

        let fm = FileManager.default
        cacheDir = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("http", isDirectory: true)
        permanentDir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("http", isDirectory: true)
        try? fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: permanentDir, withIntermediateDirectories: true)
    }

    private func key(_ url: URL) -> String {
        SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Date and location of the cached file (nothing is read yet: most lookups only need the age).
    private func diskFile(_ k: String) -> (date: Date, file: URL)? {
        // The same URL can be in both folders (live copy, then the finished one): take the newer.
        var best: (date: Date, file: URL)?
        for dir in [permanentDir, cacheDir] {
            let file = dir.appendingPathComponent(k)
            if let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
               let date = attrs[.modificationDate] as? Date, date > (best?.date ?? .distantPast) {
                best = (date, file)
            }
        }
        return best
    }

    /// Reads a file off the actor, so a slow disk doesn't hold up every other request.
    private nonisolated func read(_ file: URL) async -> Data? { try? Data(contentsOf: file) }

    /// Deletes downloads nobody has asked for in two months. (Finished events in
    /// Application Support are kept.)
    nonisolated func prune() {
        let fm = FileManager.default
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let cutoff = Date().addingTimeInterval(-60 * 86_400)
        for name in ["http", "images"] {
            let dir = caches.appendingPathComponent(name, isDirectory: true)
            for f in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
                if let d = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, d < cutoff {
                    try? fm.removeItem(at: f)
                }
            }
        }
    }

    /// Keeps recent responses in memory, at most ~48 MB: the oldest go first.
    private func remember(_ k: String, _ data: Data, date: Date) {
        if let old = memory[k] { memoryBytes -= old.data.count }
        memory[k] = (date, data)
        memoryBytes += data.count
        guard memoryBytes > memoryLimit else { return }
        for (key, v) in memory.sorted(by: { $0.value.date < $1.value.date }) {
            if memoryBytes <= memoryLimit * 3 / 4 { break }
            memory[key] = nil
            memoryBytes -= v.data.count
        }
    }

    func data(_ url: URL, maxAge: TimeInterval, permanent: Bool = false, headers: [String: String] = [:], notBefore: Date? = nil) async throws -> Data {
        let k = key(url)
        if HTTP.savedOnly {
            if let hit = memory[k] { return hit.data }
            if let disk = diskFile(k), let d = await read(disk.file) { return d }
            throw FetchError.parse("Not saved yet")
        }
        // Never later than a minute ago, so an end time still ahead can't force a download every call.
        var floor = notBefore.map { min($0, Date().addingTimeInterval(-60)) } ?? .distantPast
        // Long-lived files (season archives, logos, profiles) are not downloaded again for a pull.
        if maxAge <= 3600 { floor = max(floor, staleBefore) }
        if let hit = memory[k], Date().timeIntervalSince(hit.date) < maxAge, hit.date >= floor { return hit.data }
        let disk = diskFile(k)
        if let disk, Date().timeIntervalSince(disk.date) < maxAge, disk.date >= floor, let d = await read(disk.file) {
            remember(k, d, date: disk.date)
            return d
        }
        // The same URL asked for by several views at once is downloaded once.
        if let running = inflight[k] { return try await running.value }
        let fallback = disk?.file
        let task = Task { try await self.download(url, key: k, permanent: permanent, headers: headers, fallback: fallback) }
        inflight[k] = task
        defer { inflight[k] = nil }
        return try await task.value
    }

    private func download(_ url: URL, key k: String, permanent: Bool, headers: [String: String], fallback: URL?) async throws -> Data {
        do {
            var request = URLRequest(url: url)
            for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
            var (data, response) = try await session.data(for: request)
            // Rate limited (Wikipedia answers 429 under load): wait as asked, then try again, twice at most.
            for attempt in 1...2 {
                guard let http = response as? HTTPURLResponse, http.statusCode == 429 || http.statusCode == 503 else { break }
                let asked = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? Double(attempt * 2)
                try await Task.sleep(nanoseconds: UInt64(min(max(asked, 1), 6) * 1_000_000_000))
                (data, response) = try await session.data(for: request)
            }
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw FetchError.status(http.statusCode)
            }
            remember(k, data, date: Date())
            let dir = permanent ? permanentDir : cacheDir
            try? data.write(to: dir.appendingPathComponent(k), options: .atomic)
            return data
        } catch {
            if let fallback, let old = await read(fallback) { return old } // offline fallback
            throw error
        }
    }

    /// Parsing runs outside the actor, so one big response doesn't hold up every other request.
    nonisolated func json(_ url: URL, maxAge: TimeInterval, headers: [String: String] = [:], notBefore: Date? = nil) async throws -> J {
        let d = try await data(url, maxAge: maxAge, headers: headers, notBefore: notBefore)
        return try J(data: d)
    }

    nonisolated func text(_ url: URL, maxAge: TimeInterval, permanent: Bool = false, notBefore: Date? = nil) async throws -> String {
        let d = try await data(url, maxAge: maxAge, permanent: permanent, notBefore: notBefore)
        return String(decoding: d, as: UTF8.self)
    }

    /// 1 January of the year after `year`: a past season's copy must be from then or later.
    nonisolated static func afterSeason(_ year: Int) -> Date? {
        Calendar.current.date(from: DateComponents(year: year + 1, month: 1, day: 1))
    }

    /// Removes every cached response (memory, Caches and Application Support).
    func clearAll() {
        memory.removeAll()
        memoryBytes = 0
        let fm = FileManager.default
        for dir in [cacheDir, permanentDir] {
            for f in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] { try? fm.removeItem(at: f) }
        }
    }

    /// Removes cached copies so the next request goes to the network.
    func invalidate(_ url: URL) {
        let k = key(url)
        if let old = memory[k] { memoryBytes -= old.data.count }
        memory[k] = nil
        try? FileManager.default.removeItem(at: cacheDir.appendingPathComponent(k))
        try? FileManager.default.removeItem(at: permanentDir.appendingPathComponent(k))
    }
}
