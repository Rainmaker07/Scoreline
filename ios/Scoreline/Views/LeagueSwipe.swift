import SwiftUI
import UIKit

/// Swiping sideways on a league page moves to the next league of the same sport.
enum LeagueSwipe {
    /// The sport's leagues in the icon bar's order.
    static func siblings(of league: League, visible: [League], moved: Bool) -> [League] {
        LeagueBar.groups(visible, moved: moved).flatMap { $0 }.filter { $0.family == league.family }
    }
}

/// Where you are among the leagues of one sport.
struct LeagueDots: View {
    let count: Int
    let index: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<count, id: \.self) { i in
                Capsule().fill(.white.opacity(i == index ? 1 : 0.35))
                    .frame(width: i == index ? 14 : 5, height: 5)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}

/// The league that is about to open, coming in from the side.
struct SwipeHint: View {
    let league: League

    var body: some View {
        VStack(spacing: 8) {
            LeagueIcon(league: league, size: 44)
            Text(league.name).font(.headline).multilineTextAlignment(.center)
        }
        .padding(14)
        .frame(width: 150)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// A sideways pan on the page's scroll view. UIKit, so that it can leave alone whatever scrolls
/// sideways itself, never gets in the way of scrolling up and down, and cancels the tap under the finger.
struct HorizontalPan: UIViewRepresentable {
    var enabled: Bool
    let changed: (CGFloat) -> Void
    /// Distance and speed at release (both zero when cancelled).
    let ended: (CGFloat, CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: Probe, context: Context) {
        context.coordinator.parent = self
        context.coordinator.pan.isEnabled = enabled
    }

    static func dismantleUIView(_ view: Probe, coordinator: Coordinator) {
        coordinator.pan.view?.removeGestureRecognizer(coordinator.pan)
    }

    /// Finds the scroll view it sits in.
    final class Probe: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, let pan = coordinator?.pan, pan.view == nil else { return }
            var v = superview
            while let current = v, !(current is UIScrollView) { v = current.superview }
            guard let scroll = v as? UIScrollView else { return }
            scroll.addGestureRecognizer(pan)
            scroll.panGestureRecognizer.require(toFail: pan)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: HorizontalPan
        let pan = UIPanGestureRecognizer()

        init(_ parent: HorizontalPan) {
            self.parent = parent
            super.init()
            pan.addTarget(self, action: #selector(moved))
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
        }

        @objc private func moved() {
            let x = pan.translation(in: pan.view).x
            switch pan.state {
            case .began, .changed: parent.changed(x)
            case .ended: parent.ended(x, pan.velocity(in: pan.view).x)
            case .cancelled, .failed: parent.ended(0, 0)
            default: break
            }
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y) * 1.5
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var v = touch.view
            while let current = v, current !== pan.view {
                if current is UISegmentedControl || current is UISlider { return false }
                if let s = current as? UIScrollView, s.contentSize.width > s.bounds.width + 1 { return false }
                v = current.superview
            }
            return true
        }
    }
}
