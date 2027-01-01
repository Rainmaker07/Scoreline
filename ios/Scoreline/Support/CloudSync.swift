import Foundation
import UIKit

/// iCloud sync without CloudKit schemas: favourites and settings through the key-value store,
/// custom photos through the iCloud Documents container. Local data always works without iCloud.
enum CloudSync {
    static let keys = ["favorites", "leagueOrder", "hiddenLeagues", "newsHidden", "alertPrefs", "followedCompetitions", "followedMatches"]
    private static var applying = false
    /// Plain settings (switches and choices), synced as they are.
    static let settingKeys = ["compactRows", "leagueSwitcher", "hideScores", "whatIfEnabled"]
    /// The settings as last seen, so only a real change here is uploaded.
    private static var seen: [String: NSObject] = [:]

    private static func setting(_ key: String) -> NSObject? { UserDefaults.standard.object(forKey: key) as? NSObject }

    /// Uploads the settings changed on this iPhone.
    private static func pushSettings() {
        for k in settingKeys {
            guard let v = setting(k), v != seen[k] else { continue }
            seen[k] = v
            NSUbiquitousKeyValueStore.default.set(v, forKey: k)
        }
    }

    private static func pullSettings(_ changed: [String]) {
        for k in changed where settingKeys.contains(k) {
            guard let v = NSUbiquitousKeyValueStore.default.object(forKey: k) as? NSObject else { continue }
            seen[k] = v
            if v != setting(k) {
                UserDefaults.standard.set(v, forKey: k)
                // Alerts follow no-spoiler mode.
                if k == Spoilers.key { Task { @MainActor in await AlertEngine.shared.refresh() } }
            }
        }
    }

    static func start() {
        let kv = NSUbiquitousKeyValueStore.default
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: nil, queue: .main) { note in
            let changed = (note.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String]) ?? keys
            pull(changed)
            pullSettings(changed)
        }
        kv.synchronize()
        // First run on this iPhone: take what iCloud already has; otherwise upload what we have.
        for k in keys {
            if kv.data(forKey: k) == nil, let d = UserDefaults.standard.data(forKey: k) { kv.set(d, forKey: k) }
        }
        pull(keys)
        // Settings: iCloud's value where it has one, otherwise this iPhone's goes up.
        pullSettings(settingKeys)
        pushSettings()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            pushSettings()
        }
        Task { @MainActor in CloudPhotos.changed() }
    }

    static func push(_ key: String, _ data: Data) {
        guard !applying, keys.contains(key) else { return }
        NSUbiquitousKeyValueStore.default.set(data, forKey: key)
    }

    private static func pull(_ changed: [String]) {
        let kv = NSUbiquitousKeyValueStore.default
        for k in changed where keys.contains(k) {
            guard let d = kv.data(forKey: k), d != UserDefaults.standard.data(forKey: k) else { continue }
            UserDefaults.standard.set(d, forKey: k)
            applying = true
            AppStore.shared.applyRemote(k)
            applying = false
        }
    }

    /// For Settings: is the user signed in to iCloud for this app?
    static var available: Bool { FileManager.default.ubiquityIdentityToken != nil }
}

/// Custom photos in iCloud Documents/CustomPhotos: the JPEGs plus `index.json` (entries and removals).
enum CloudPhotos {
    private struct Index: Codable {
        var entries: [CustomPhotos.Entry] = []
        var removed: [String: Date] = [:]
    }

    private static let removedKey = "customPhotosRemoved"
    private static var running = false
    private static var again = false

    static func markRemoved(_ key: String) {
        var r = removedMap()
        r[key] = Date()
        if let d = try? JSONEncoder().encode(r) { UserDefaults.standard.set(d, forKey: removedKey) }
    }

    private static func removedMap() -> [String: Date] {
        guard let d = UserDefaults.standard.data(forKey: removedKey) else { return [:] }
        return (try? JSONDecoder().decode([String: Date].self, from: d)) ?? [:]
    }

    /// Call after any local change (and at launch): runs one sync, then repeats a few times
    /// so files that iCloud downloads late are picked up.
    @MainActor static func changed() {
        if running { again = true; return }
        running = true
        Task {
            var rounds = 0
            repeat {
                again = false
                await sync()
                rounds += 1
                if rounds < 4 && !again { try? await Task.sleep(nanoseconds: 6_000_000_000); again = true }
            } while again && rounds < 6
            running = false
        }
    }

    @MainActor private static func sync() async {
        let store = CustomPhotos.shared
        let local = Array(store.entries.values)
        let localDir = store.dir
        let removedLocal = removedMap()
        let result: (Index, [String: URL])? = await Task.detached(priority: .utility) { () -> (Index, [String: URL])? in
            let fm = FileManager.default
            guard let root = fm.url(forUbiquityContainerIdentifier: nil) else { return nil }
            let dir = root.appendingPathComponent("Documents/CustomPhotos", isDirectory: true)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let indexURL = dir.appendingPathComponent("index.json")
            try? fm.startDownloadingUbiquitousItem(at: indexURL)
            var remote = Index()
            var indexRead = false
            if let d = try? Data(contentsOf: indexURL), let i = try? JSONDecoder().decode(Index.self, from: d) {
                remote = i
                indexRead = true
            }
            if !indexRead {
                // An index that exists but hasn't been downloaded yet (new phone, reinstall) must not be
                // taken for an empty one: writing then would wipe every photo in iCloud. Try again later.
                let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
                let coming = fm.fileExists(atPath: indexURL.path)
                    || names.contains { $0 == ".index.json.icloud" || $0.hasSuffix(".jpg") || $0.hasSuffix(".jpg.icloud") }
                if coming { return nil }
            }
            var files: [String: URL] = [:]
            for e in remote.entries {
                let name = CloudPhotos.fileName(e.id)
                let u = dir.appendingPathComponent(name)
                try? fm.startDownloadingUbiquitousItem(at: u)
                files[e.id] = u
            }
            // Upload local photos the cloud lacks or has older.
            var merged = remote
            for e in local {
                let name = CloudPhotos.fileName(e.id)
                let src = localDir.appendingPathComponent(name)
                guard fm.fileExists(atPath: src.path) else { continue }
                if let r = merged.entries.first(where: { $0.id == e.id }), r.added >= e.added { continue }
                if let t = merged.removed[e.id], t > e.added { continue }
                let dst = dir.appendingPathComponent(name)
                try? fm.removeItem(at: dst)
                if (try? fm.copyItem(at: src, to: dst)) != nil {
                    merged.entries.removeAll { $0.id == e.id }
                    merged.entries.append(e)
                    merged.removed[e.id] = nil
                }
            }
            for (k, t) in removedLocal where !local.contains(where: { $0.id == k }) {
                if let r = merged.entries.first(where: { $0.id == k }), r.added < t {
                    merged.entries.removeAll { $0.id == k }
                    try? fm.removeItem(at: dir.appendingPathComponent(CloudPhotos.fileName(k)))
                }
                if (merged.removed[k] ?? .distantPast) < t { merged.removed[k] = t }
            }
            // Without an index and with nothing of our own, there is nothing to write.
            let nothingToSay = !indexRead && merged.entries.isEmpty && merged.removed.isEmpty
            if !nothingToSay, let d = try? JSONEncoder().encode(merged) { try? d.write(to: indexURL, options: .atomic) }
            var out: [String: URL] = [:]
            for e in merged.entries { out[e.id] = dir.appendingPathComponent(CloudPhotos.fileName(e.id)) }
            return (merged, out)
        }.value
        guard let (index, urls) = result else { return }
        // Apply the cloud state to this iPhone.
        var changedLocal = false
        for (k, t) in index.removed {
            if let e = store.entries[k], e.added < t {
                try? FileManager.default.removeItem(at: store.fileName(k))
                store.images[k] = nil
                store.entries[k] = nil
                changedLocal = true
            }
        }
        for e in index.entries {
            if let mine = store.entries[e.id], mine.added >= e.added { continue }
            if let t = removedLocal[e.id], t > e.added { continue }
            guard let src = urls[e.id], let data = try? Data(contentsOf: src), UIImage(data: data) != nil else { continue }
            try? data.write(to: store.fileName(e.id), options: .atomic)
            store.images[e.id] = nil
            store.entries[e.id] = e
            changedLocal = true
        }
        if changedLocal, let d = try? JSONEncoder().encode(Array(store.entries.values)) {
            UserDefaults.standard.set(d, forKey: "customPhotos")
        }
    }

    nonisolated static func fileName(_ key: String) -> String {
        let safe = key.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }.joined()
        return "\(safe).jpg"
    }
}
