import SwiftUI
import UIKit

/// Scrolls a SwiftUI `ScrollView` from the controller by driving the `UIScrollView` behind it
/// directly: the right stick moves it every frame without redrawing the page, and the d-pad can
/// page past the last thing that takes focus.
///
/// Put `PageScrollerAnchor(scroller:)` in the scroll view's content as a background; it finds
/// the scroll view it sits in. Until it has, every call does nothing.
final class PageScroller {
    fileprivate(set) weak var scrollView: UIScrollView?

    private var minY: CGFloat { -(scrollView?.adjustedContentInset.top ?? 0) }

    private var maxY: CGFloat {
        guard let view = scrollView else { return 0 }
        return max(minY, view.contentSize.height + view.adjustedContentInset.bottom - view.bounds.height)
    }

    var isAtTop: Bool {
        guard let view = scrollView else { return true }
        return view.contentOffset.y <= minY + 1
    }

    var isAtBottom: Bool {
        guard let view = scrollView else { return true }
        return view.contentOffset.y >= maxY - 1
    }

    /// Moves the page by `dy` points straight away. Returns false when it's already at that end.
    @discardableResult
    func scroll(by dy: CGFloat) -> Bool {
        guard let view = scrollView, dy != 0 else { return false }
        let y = min(max(view.contentOffset.y + dy, minY), maxY)
        guard abs(y - view.contentOffset.y) > 0.01 else { return false }
        view.setContentOffset(CGPoint(x: view.contentOffset.x, y: y), animated: false)
        return true
    }

    /// About a screen down (1) or up (-1), animated. Returns false when there's nowhere to go.
    @discardableResult
    func page(_ direction: Int) -> Bool {
        guard let view = scrollView else { return false }
        let step = max(view.bounds.height * 0.8, 120) * CGFloat(direction)
        let y = min(max(view.contentOffset.y + step, minY), maxY)
        guard abs(y - view.contentOffset.y) > 1 else { return false }
        view.setContentOffset(CGPoint(x: view.contentOffset.x, y: y), animated: true)
        return true
    }

    /// Back to the very top, animated.
    func scrollToTop() {
        guard let view = scrollView else { return }
        view.setContentOffset(CGPoint(x: view.contentOffset.x, y: minY), animated: true)
    }

    /// One frame of the right stick. It scrolls faster the further it's pushed (up to about
    /// 1,800 points a second), with a small dead zone so a resting stick doesn't drift.
    /// Returns true if the page moved.
    @discardableResult
    func apply(_ frame: AnalogFrame) -> Bool {
        let raw = frame.right.dy
        let deadZone: CGFloat = 0.15
        guard abs(raw) > deadZone else { return false }
        let amount = (abs(raw) - deadZone) / (1 - deadZone)
        let speed: CGFloat = 1800 * amount * amount
        return scroll(by: speed * CGFloat(frame.dt) * (raw > 0 ? 1 : -1))
    }
}

/// An invisible view that tells a `PageScroller` which `UIScrollView` it's inside.
struct PageScrollerAnchor: UIViewRepresentable {
    let scroller: PageScroller

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.scroller = scroller
        return view
    }

    func updateUIView(_ uiView: AnchorView, context: Context) {
        uiView.scroller = scroller
        uiView.attach()
    }

    final class AnchorView: UIView {
        weak var scroller: PageScroller?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attach()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            attach()
        }

        /// Walks up to the nearest scroll view.
        func attach() {
            guard let scroller, window != nil else { return }
            if let current = scroller.scrollView, current.window != nil, isDescendant(of: current) { return }
            var view = superview
            while let candidate = view {
                if let scrollView = candidate as? UIScrollView {
                    scroller.scrollView = scrollView
                    return
                }
                view = candidate.superview
            }
        }
    }
}
