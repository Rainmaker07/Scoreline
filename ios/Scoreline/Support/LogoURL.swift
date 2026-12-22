import Foundation

/// ESPN serves a dark-mode version of most team logos (light outline, built
/// for black backgrounds). Try that first, then fall back to the standard one.
enum LogoURL {
    static func candidates(_ url: URL?) -> [URL] {
        guard let url else { return [] }
        let s = url.absoluteString
        if s.contains("a.espncdn.com/i/teamlogos/"), s.contains("/500/") {
            let dark = s.replacingOccurrences(of: "/500/", with: "/500-dark/")
            if let d = URL(string: dark) { return [d, url] }
        }
        return [url]
    }
}
