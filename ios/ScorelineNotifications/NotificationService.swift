import UIKit
import UserNotifications

/// Adds the team logos to a push from the push server before it is shown.
/// If anything fails, the notification appears without a picture.
final class NotificationService: UNNotificationServiceExtension {
    private var handler: ((UNNotificationContent) -> Void)?
    private var content: UNNotificationContent?
    private var work: Task<Void, Never>?
    private let lock = NSLock()

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        handler = contentHandler
        content = request.content
        guard let changed = request.content.mutableCopy() as? UNMutableNotificationContent,
              let addresses = request.content.userInfo["logos"] as? [String], !addresses.isEmpty else {
            deliver(request.content)
            return
        }
        work = Task {
            var images: [UIImage] = []
            for address in addresses.prefix(2) {
                if let image = await NotificationArt.download(address) { images.append(image) }
            }
            NotificationArt.attach(images, to: changed)
            deliver(changed)
        }
    }

    override func serviceExtensionTimeWillExpire() {
        work?.cancel()
        if let content { deliver(content) }
    }

    private func deliver(_ result: UNNotificationContent) {
        lock.lock()
        let send = handler
        handler = nil
        lock.unlock()
        send?(result)
    }
}
