import SwiftUI

@main
struct ScorelineWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            WatchHome()
                .environmentObject(WatchStore.shared)
                .onOpenURL { url in WatchStore.shared.open(url) }
        }
        .onChange(of: phase) { _, now in
            if now == .background { WatchDelegate.scheduleRefresh() }
        }
    }
}
