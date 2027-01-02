import SwiftUI

/// How often a page about one game looks again: often while it's live and around the start,
/// now and then on match day, otherwise not at all.
func gamePoll(_ state: GameState, start: Date, live: TimeInterval) -> TimeInterval? {
    switch state {
    case .live: return live
    case .post: return nil
    case .pre:
        let wait = start.timeIntervalSinceNow
        if wait < -4 * 3600 || wait > 12 * 3600 { return nil }
        return wait < 600 ? 30 : 300
    }
}

private struct RefreshTickKey: EnvironmentKey { static let defaultValue = 0 }

extension EnvironmentValues {
    /// Goes up with every pull-to-refresh: what is on screen loads again, keeping what it shows.
    var refreshTick: Int {
        get { self[RefreshTickKey.self] }
        set { self[RefreshTickKey.self] = newValue }
    }
}

/// Keeps the pull-to-refresh spinner until the pages have their new data.
enum Refreshing {
    private static let lock = NSLock()
    private static var pending = 0

    static func begin() { lock.lock(); pending += 1; lock.unlock() }
    static func end() { lock.lock(); pending -= 1; lock.unlock() }
    private static var busy: Bool { lock.lock(); defer { lock.unlock() }; return pending > 0 }

    static func run(_ bump: @MainActor () -> Void) async {
        await HTTP.shared.requireFresh()
        await bump()
        try? await Task.sleep(nanoseconds: 300_000_000)
        // At most eight seconds: a slow source finishes on its own.
        for _ in 0..<77 where busy { try? await Task.sleep(nanoseconds: 100_000_000) }
    }
}

private struct PollingPausedKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var pollingPaused: Bool {
        get { self[PollingPausedKey.self] }
        set { self[PollingPausedKey.self] = newValue }
    }
}

/// Loads a value when `id` changes, optionally re-polling on an interval that
/// depends on the last result (e.g. faster while a game is live).
struct Loader<T, Content: View>: View {
    let id: String
    var poll: (T) -> TimeInterval? = { _ in nil }
    /// Show what is saved on the phone at once, then load. Only for loads that go through `HTTP`
    /// and keep no cache of their own.
    var savedFirst = false
    /// Say so when the server couldn't be reached and this is the saved copy.
    var showsAge = false
    /// On Home: no spinner or error card of its own, it only reports where it is (`HomeProgressKey`).
    var quiet = false
    let load: () async throws -> T
    @ViewBuilder let content: (T) -> Content

    @State private var value: T?
    @State private var failure: String?
    @State private var loadedID: String?
    @Environment(\.scenePhase) private var scenePhase
    /// True while the page is out of sight: it stops polling.
    @Environment(\.pollingPaused) private var paused
    @State private var wasAway = false
    /// Counts returns from the background: each one loads again.
    @State private var returns = 0
    @Environment(\.refreshTick) private var tick
    @State private var seenTick: Int?
    @State private var retries = 0
    @State private var staleSince: Date?
    @State private var refused = false

    var body: some View {
        Group {
            if let value {
                if showsAge {
                    VStack(spacing: 0) {
                        if let staleSince { StaleLine(since: staleSince, refused: refused) }
                        content(value)
                    }
                } else {
                    // On Home, saved scores carry no line of their own: Home says it once.
                    content(value)
                        .transformPreference(HomeProgressKey.self) { p in if quiet && refused { p.refused += 1 } }
                }
            } else if quiet {
                Color.clear.frame(height: 0)
                    .preference(key: HomeProgressKey.self,
                                value: failure == nil ? HomeProgress(loading: 1)
                                    : HomeProgress(failed: 1, refused: refused ? 1 : 0))
            } else if let failure {
                VStack(spacing: 8) {
                    MessageCard(text: failure, isError: true)
                    Button("Try now") {
                        self.failure = nil
                        Task { await HTTP.shared.allowAgain(); retries += 1 }
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.bordered)
                }
            } else {
                ProgressView()
                    .tint(.white)
                    .frame(maxWidth: .infinity)
                    .padding(30)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { wasAway = true }
            if phase == .active && wasAway {
                wasAway = false
                Task { await HTTP.shared.allowAgain(); returns += 1 }
            }
        }
        .task(id: "\(id)#\(returns)#\(paused)#\(tick)#\(retries)") {
            var pulled = seenTick != nil && seenTick != tick
            seenTick = tick
            if paused && loadedID == id { return }
            if pulled { Refreshing.begin() }
            defer { if pulled { Refreshing.end() } }
            if loadedID != id {
                // Show the last result for this page at once, then refresh it.
                value = LoaderMemory.get(id) as? T
                failure = nil
                staleSince = nil
                refused = false
                if value == nil && savedFirst,
                   let saved = try? await HTTP.$savedOnly.withValue(true, operation: { try await load() }) {
                    if Task.isCancelled { return }
                    value = saved
                }
            }
            while !Task.isCancelled {
                do {
                    let note = HTTP.StaleNote()
                    let v = try await HTTP.$staleNote.withValue(note, operation: { try await load() })
                    if Task.isCancelled { return }
                    staleSince = note.date
                    refused = note.refused
                    value = v
                    LoaderMemory.set(id, v)
                    failure = nil
                    loadedID = id
                    if pulled { pulled = false; Refreshing.end() }
                    // The saved copy: look again soon.
                    let again = showsAge && note.date != nil ? min(poll(v) ?? 30, 30) : poll(v)
                    guard !paused, let next = again else { return }
                    try await Task.sleep(nanoseconds: UInt64(next * 1_000_000_000))
                } catch {
                    if Task.isCancelled { return }
                    if case FetchError.refused = error { refused = true }
                    if value == nil {
                        if case FetchError.refused = error {
                            failure = "ESPN refused this connection. A VPN can cause this."
                        } else if let e = error as? FetchError, case .status = e {
                            failure = "Not available right now. Trying again shortly."
                        } else {
                            failure = error.localizedDescription
                        }
                    }
                    if pulled { pulled = false; Refreshing.end() }
                    // Out of sight: tried again when the page comes back.
                    if paused { return }
                    try? await Task.sleep(nanoseconds: 30_000_000_000)
                }
            }
        }
    }
}

/// "Couldn’t update · from 09:06" above saved scores, with the reason when ESPN refused.
private struct StaleLine: View {
    let since: Date
    var refused = false
    var body: some View {
        let when = Calendar.current.isDateInToday(since) ? Fmt.time(since) : "\(Fmt.day(since)) \(Fmt.time(since))"
        let text = refused ? "ESPN refused this connection · from \(when)\nA VPN can cause this." : "Couldn’t update · from \(when)"
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.orange)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
    }
}

/// Last loaded value per page, so going back or switching tabs is instant.
enum LoaderMemory {
    private final class Box { let value: Any; init(_ v: Any) { value = v } }
    private static let cache: NSCache<NSString, Box> = {
        let c = NSCache<NSString, Box>()
        c.countLimit = 200
        return c
    }()
    static func get(_ id: String) -> Any? { cache.object(forKey: id as NSString)?.value }
    static func set(_ id: String, _ value: Any) { cache.setObject(Box(value), forKey: id as NSString) }
    static func clear() { cache.removeAllObjects() }
}
