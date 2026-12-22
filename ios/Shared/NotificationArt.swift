#if os(iOS)
import UIKit
import UserNotifications

/// The small picture on the right of a notification: one team logo, or two set diagonally.
/// Used by the app (its own notifications) and the notification extension (pushes).
enum NotificationArt {
    static func picture(_ logos: [UIImage]) -> UIImage {
        let side: CGFloat = 300
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            func draw(_ image: UIImage, in box: CGRect) {
                let k = min(box.width / max(image.size.width, 1), box.height / max(image.size.height, 1))
                let w = image.size.width * k, h = image.size.height * k
                image.draw(in: CGRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h))
            }
            if logos.count >= 2 {
                draw(logos[0], in: CGRect(x: 0, y: 0, width: 180, height: 180))
                draw(logos[1], in: CGRect(x: 120, y: 120, width: 180, height: 180))
            } else if let one = logos.first {
                draw(one, in: CGRect(x: 0, y: 0, width: side, height: side))
            }
        }
    }

    static func attach(_ logos: [UIImage], to content: UNMutableNotificationContent) {
        guard !logos.isEmpty, let png = picture(logos).pngData() else { return }
        // The system moves the file into its own store, so every notification needs a new one.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("notify-\(UUID().uuidString).png")
        guard (try? png.write(to: file)) != nil,
              let attachment = try? UNNotificationAttachment(identifier: "logos", url: file) else { return }
        content.attachments = [attachment]
    }

    /// Downloads a logo (for the extension, which has none of the app's caches).
    static func download(_ address: String) async -> UIImage? {
        guard let url = URL(string: drawable(address)) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("Scoreline/1.0 (iOS; personal non-commercial app)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return UIImage(data: data)
    }

    /// iOS can't draw SVG files; Wikimedia offers each one as a PNG too.
    static func drawable(_ address: String) -> String {
        guard address.lowercased().hasSuffix(".svg"), address.contains("upload.wikimedia.org/wikipedia/"),
              !address.contains("/thumb/") else { return address }
        var parts = address.components(separatedBy: "/")
        // https:, "", host, wikipedia, <wiki>, a, ab, File.svg
        guard parts.count >= 8, let name = parts.last else { return address }
        parts.insert("thumb", at: 5)
        parts.append("330px-\(name).png")
        return parts.joined(separator: "/")
    }
}
#endif
