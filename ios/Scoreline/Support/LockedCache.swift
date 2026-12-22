import Foundation

/// A dictionary that is safe to read and write from several tasks at once.
/// (Plain static dictionaries written by concurrent loads can crash the app.)
final class LockedCache<Key: Hashable, Value>: @unchecked Sendable {
    private var storage: [Key: Value] = [:]
    private let lock = NSLock()

    subscript(key: Key) -> Value? {
        get { lock.lock(); defer { lock.unlock() }; return storage[key] }
        set { lock.lock(); storage[key] = newValue; lock.unlock() }
    }

    func removeAll() { lock.lock(); storage.removeAll(); lock.unlock() }
}

/// Picture and logo lookups: a result is kept, "nothing found" only for ten minutes,
/// so a network error doesn't leave something missing until the app is restarted.
final class LookupCache: @unchecked Sendable {
    private let found = LockedCache<String, URL>()
    private let missed = LockedCache<String, Date>()

    subscript(key: String) -> URL?? {
        get {
            if let url = found[key] { return .some(url) }
            if let at = missed[key], Date().timeIntervalSince(at) < 600 { return .some(nil) }
            return nil
        }
        set {
            guard let value = newValue else { found[key] = nil; missed[key] = nil; return }
            found[key] = value
            missed[key] = value == nil ? Date() : nil
        }
    }

    func removeAll() { found.removeAll(); missed.removeAll() }
}
