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

    var body: some View {
        Group {
            if let value {
                content(value)
            } else if let failure {
                MessageCard(text: "Couldn’t load: \(failure)", isError: true)
            } else {
                ProgressView()
                    .tint(.white)
                    .frame(maxWidth: .infinity)
                    .padding(30)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { wasAway = true }
            if phase == .active && wasAway { wasAway = false; returns += 1 }
        }
        .task(id: "\(id)#\(returns)#\(paused)") {
            if paused && loadedID == id { return }
            if loadedID != id {
                // Show the last result for this page at once, then refresh it.
                value = LoaderMemory.get(id) as? T
                failure = nil
                if value == nil && savedFirst,
                   let saved = try? await HTTP.$savedOnly.withValue(true, operation: { try await load() }) {
                    if Task.isCancelled { return }
                    value = saved
                }
            }
            while !Task.isCancelled {
                do {
                    let v = try await load()
                    if Task.isCancelled { return }
                    value = v
                    LoaderMemory.set(id, v)
                    failure = nil
                    loadedID = id
                    guard !paused, let next = poll(v) else { return }
                    try await Task.sleep(nanoseconds: UInt64(next * 1_000_000_000))
                } catch {
                    if Task.isCancelled { return }
                    if value == nil { failure = error.localizedDescription }
                    // Out of sight: tried again when the page comes back.
                    if paused { return }
                    try? await Task.sleep(nanoseconds: 60_000_000_000)
                }
            }
        }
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
