import Combine
import Foundation
import WatchConnectivity

/// Hands the followed teams and the visible leagues to the Apple Watch app, which loads scores itself.
final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()
    private var watch: AnyCancellable?

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        let store = AppStore.shared
        let changes: [AnyPublisher<Void, Never>] = [
            store.$favorites.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            store.$followedCompetitions.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            store.$hiddenLeagues.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            store.$leagueOrder.dropFirst().map { _ in () }.eraseToAnyPublisher(),
        ]
        watch = Publishers.MergeMany(changes)
            .debounce(for: .seconds(1), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.send() }
    }

    private func send() {
        DispatchQueue.main.async {
            let session = WCSession.default
            guard session.activationState == .activated, session.isWatchAppInstalled else { return }
            let store = AppStore.shared
            let teams = store.favorites.filter { $0.kind == .team && !store.hiddenLeagues.contains($0.leagueId) }
            guard let data = try? JSONEncoder().encode(teams) else { return }
            // The time makes every context a new one, so a freshly installed watch app gets it too.
            try? session.updateApplicationContext([
                "favorites": data,
                "leagues": store.visibleLeagues.filter { $0.isTeamSport && $0.hasTeamPages }.map(\.id),
                "competitions": Array(store.followedCompetitions.subtracting(store.hiddenLeagues)),
                "removed": Array(store.hiddenLeagues),
                "sent": Date(),
            ])
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) { send() }
    func sessionWatchStateDidChange(_ session: WCSession) { send() }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
