import CryptoKit
import Foundation

enum FetchError: LocalizedError {
    case status(Int)
    case parse(String)
    /// ESPN answered 403: it turns some connections away altogether (a VPN's address, for one).
    case refused

    var errorDescription: String? {
        switch self {
        case .status(let c): return "Server returned \(c)"
        case .parse(let m): return m
        case .refused: return "ESPN refused this connection (403). A VPN can cause this."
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
    /// One response and when it was downloaded (`stale`: the download failed, this is the saved one).
    private struct Copy {
        let date: Date
        let data: Data
        var stale = false
        /// The download failed because the server refused this connection.
        var refused = false
    }

    /// Collects the age of saved copies used because a download failed, for "Couldn't update".
    final class StaleNote: @unchecked Sendable {
        private let lock = NSLock()
        private var oldest: Date?
        var date: Date? { lock.lock(); defer { lock.unlock() }; return oldest }
        private var turnedAway = false
        var refused: Bool { lock.lock(); defer { lock.unlock() }; return turnedAway }
        func add(_ d: Date, refused: Bool) {
            lock.lock(); oldest = min(oldest ?? d, d); turnedAway = turnedAway || refused; lock.unlock()
        }
    }
    @TaskLocal static var staleNote: StaleNote?

    /// At most this many downloads at once from one server: a burst gets the phone turned away.
    private let perHost = 6
    private var active: [String: Int] = [:]
    private var queued: [String: [CheckedContinuation<Void, Never>]] = [:]

    private func enter(_ host: String) async {
        if active[host, default: 0] < perHost { active[host, default: 0] += 1; return }
        // The one that finishes hands its place over.
        await withCheckedContinuation { queued[host, default: []].append($0) }
    }

    private func leave(_ host: String) {
        if queued[host]?.isEmpty == false { queued[host]?.removeFirst().resume() } else { active[host, default: 1] -= 1 }
    }

    private var memory: [String: Copy] = [:]
    private var memoryBytes = 0
    /// Short-lived copies older than this are fetched again (set by pull-to-refresh).
    private var staleBefore = Date.distantPast

    func requireFresh() { staleBefore = Date(); allowAgain() }

    /// A server that refused is left alone this long, unless the user asks again.
    private let refusalPause: TimeInterval = 180
    private var refusedUntil: [String: Date] = [:]

    nonisolated static func isRefusal(status: Int, host: String) -> Bool {
        status == 403 && host.hasSuffix(".api.espn.com")
    }

    func isRefused(_ host: String) -> Bool { (refusedUntil[host] ?? .distantPast) > Date() }

    /// Pull to refresh, "Try now" or coming back to the app: the connection may have changed.
    func allowAgain() { refusedUntil = [:] }
    #if os(watchOS) || WIDGET
    private let memoryLimit = 6 << 20
    private let parsedLimit = 1 << 20
    #else
    private let memoryLimit = 48 << 20
    private let parsedLimit = 4 << 20
    #endif
    private var inflight: [String: Task<Copy, Error>] = [:]

    /// Recent responses already parsed (`size` is the response's, the parsed form is several times larger).
    private struct Parsed {
        let date: Date
        let value: Any
        let size: Int
        var used: Date
    }
    private var parsedCache: [String: Parsed] = [:]
    private var parsing: [String: (date: Date, task: Task<Any, Error>)] = [:]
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
        let digits = Array("0123456789abcdef".utf8)
        var out: [UInt8] = []
        out.reserveCapacity(64)
        for byte in SHA256.hash(data: Data(url.absoluteString.utf8)) {
            out.append(digits[Int(byte >> 4)])
            out.append(digits[Int(byte & 15)])
        }
        return String(decoding: out, as: UTF8.self)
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

    /// Deletes downloads older than two months. (Finished events in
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
        memory[k] = nil
        // A single huge file (a whole tennis season) would push out everything else.
        guard data.count <= memoryLimit / 8 else { return }
        memory[k] = Copy(date: date, data: data)
        memoryBytes += data.count
        guard memoryBytes > memoryLimit else { return }
        for (key, v) in memory.sorted(by: { $0.value.date < $1.value.date }) {
            if memoryBytes <= memoryLimit * 3 / 4 { break }
            memory[key] = nil
            memoryBytes -= v.data.count
        }
    }

    func data(_ url: URL, maxAge: TimeInterval, permanent: Bool = false, headers: [String: String] = [:], notBefore: Date? = nil) async throws -> Data {
        try await copy(url, key: key(url), maxAge: maxAge, permanent: permanent, headers: headers, notBefore: notBefore).data
    }

    private func copy(_ url: URL, key k: String, maxAge: TimeInterval, permanent: Bool = false, headers: [String: String], notBefore: Date?) async throws -> Copy {
        if HTTP.savedOnly {
            if let hit = memory[k] { return hit }
            if let disk = diskFile(k), let d = await read(disk.file) { return Copy(date: disk.date, data: d) }
            throw FetchError.parse("Not saved yet")
        }
        // Never later than a minute ago, so an end time still ahead can't force a download every call.
        var floor = notBefore.map { min($0, Date().addingTimeInterval(-60)) } ?? .distantPast
        // Long-lived files (season archives, logos, profiles) are not downloaded again for a pull.
        if maxAge <= 3600 { floor = max(floor, staleBefore) }
        if let hit = memory[k], Date().timeIntervalSince(hit.date) < maxAge, hit.date >= floor { return hit }
        let disk = diskFile(k)
        if let disk, Date().timeIntervalSince(disk.date) < maxAge, disk.date >= floor, let d = await read(disk.file) {
            remember(k, d, date: disk.date)
            return Copy(date: disk.date, data: d)
        }
        // The same URL asked for by several views at once is downloaded once.
        if let running = inflight[k] { return noted(try await running.value) }
        let fallback = disk
        let task = Task { try await self.download(url, key: k, permanent: permanent, headers: headers, fallback: fallback) }
        inflight[k] = task
        defer { inflight[k] = nil }
        return noted(try await task.value)
    }

    private func noted(_ c: Copy) -> Copy {
        if c.stale { HTTP.staleNote?.add(c.date, refused: c.refused) }
        return c
    }

    private func download(_ url: URL, key k: String, permanent: Bool, headers: [String: String], fallback: (date: Date, file: URL)?) async throws -> Copy {
        let host = url.host ?? ""
        await enter(host)
        defer { leave(host) }
        do {
            // Refused a moment ago: don't ask again yet.
            if isRefused(host) { throw FetchError.refused }
            var request = URLRequest(url: url)
            for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
            var (data, response) = try await session.data(for: request)
            // Rate limited (Wikipedia answers 429 under load): wait as asked, then try again, twice at most.
            // A gateway error is usually gone a moment later: one more try. (ESPN keeps plain 500s cached: no use.)
            for attempt in 1...2 {
                guard let http = response as? HTTPURLResponse else { break }
                let limited = http.statusCode == 429 || http.statusCode == 503
                guard limited || (attempt == 1 && [502, 504].contains(http.statusCode)) else { break }
                let asked = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? Double(attempt * 2)
                try await Task.sleep(nanoseconds: UInt64(min(max(asked, 1), 6) * 1_000_000_000))
                (data, response) = try await session.data(for: request)
            }
            if let http = response as? HTTPURLResponse, HTTP.isRefusal(status: http.statusCode, host: host) {
                refusedUntil[host] = Date().addingTimeInterval(refusalPause)
                throw FetchError.refused
            }
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw FetchError.status(http.statusCode)
            }
            let now = Date()
            remember(k, data, date: now)
            let dir = permanent ? permanentDir : cacheDir
            try? data.write(to: dir.appendingPathComponent(k), options: .atomic)
            #if os(iOS) && !WIDGET
            await NetStatus.shared.received()
            #endif
            return Copy(date: now, data: data)
        } catch {
            #if os(iOS) && !WIDGET
            if (error as? URLError) != nil, (error as? URLError)?.code != .cancelled { await NetStatus.shared.lost() }
            #endif
            var refused = false
            if case FetchError.refused = error { refused = true }
            // Offline fallback.
            if let fallback, let old = await read(fallback.file) {
                return Copy(date: fallback.date, data: old, stale: true, refused: refused)
            }
            throw error
        }
    }

    /// Parsing runs outside the actor, so one big response doesn't hold up every other request.
    nonisolated func json(_ url: URL, maxAge: TimeInterval, headers: [String: String] = [:], notBefore: Date? = nil) async throws -> J {
        try await parsed(url, maxAge: maxAge, headers: headers, notBefore: notBefore) { try J(data: $0) }
    }

    /// A response turned into something else. Several views asking for the same scoreboard share one
    /// parse, and a copy that hasn't changed isn't parsed again. One URL always goes with one `parse`.
    func parsed<T>(_ url: URL, maxAge: TimeInterval, headers: [String: String] = [:], notBefore: Date? = nil,
                   parse: @escaping (Data) throws -> T) async throws -> T {
        let k = key(url)
        let c = try await copy(url, key: k, maxAge: maxAge, headers: headers, notBefore: notBefore)
        if let hit = parsedCache[k], hit.date == c.date, let value = hit.value as? T {
            parsedCache[k]?.used = Date()
            return value
        }
        if let running = parsing[k], running.date == c.date, let value = try await running.task.value as? T { return value }
        let source = c.data
        let task = Task.detached(priority: Task.currentPriority) { () throws -> Any in try parse(source) }
        parsing[k] = (c.date, task)
        defer { if parsing[k]?.date == c.date { parsing[k] = nil } }
        guard let value = try await task.value as? T else { throw FetchError.parse("Unexpected data") }
        keep(k, Parsed(date: c.date, value: value, size: source.count, used: Date()))
        return value
    }

    private func keep(_ k: String, _ new: Parsed) {
        parsedCache[k] = nil
        guard new.size <= parsedLimit / 2 else { return }
        parsedCache[k] = new
        var total = parsedCache.values.reduce(0) { $0 + $1.size }
        guard total > parsedLimit else { return }
        for (key, old) in parsedCache.sorted(by: { $0.value.used < $1.value.used }) where key != k {
            if total <= parsedLimit { break }
            parsedCache[key] = nil
            total -= old.size
        }
    }

    /// iOS is short of memory: everything here can be read from the disk again.
    func dropMemory() {
        memory.removeAll()
        memoryBytes = 0
        parsedCache.removeAll()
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
        dropMemory()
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
        parsedCache[k] = nil
        try? FileManager.default.removeItem(at: cacheDir.appendingPathComponent(k))
        try? FileManager.default.removeItem(at: permanentDir.appendingPathComponent(k))
    }
}
