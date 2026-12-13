import AppKit
import SwiftUI

// The Mac's version of PageScroller.swift: the right stick and d-pad scroll a SwiftUI ScrollView
// by driving the NSScrollView behind it.

final class PageScroller {
    fileprivate(set) weak var scrollView: NSScrollView?

    private var clip: NSClipView? { scrollView?.contentView }

    /// SwiftUI's document views are flipped (y grows down the page); this handles either way.
    private var flipped: Bool { scrollView?.documentView?.isFlipped ?? true }

    private var maxOffset: CGFloat {
        guard let clip, let document = scrollView?.documentView else { return 0 }
        return max(0, document.frame.height - clip.bounds.height)
    }

    /// How far down the page is, from 0 at the top.
    private var downOffset: CGFloat {
        guard let clip else { return 0 }
        return flipped ? clip.bounds.origin.y : maxOffset - clip.bounds.origin.y
    }

    var isAtTop: Bool { downOffset <= 1 }
    var isAtBottom: Bool { downOffset >= maxOffset - 1 }

    private func setDownOffset(_ value: CGFloat, animated: Bool) {
        guard let clip, let scrollView else { return }
        let y = flipped ? value : maxOffset - value
        let origin = NSPoint(x: clip.bounds.origin.x, y: y)
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                clip.animator().setBoundsOrigin(origin)
            } completionHandler: {
                scrollView.reflectScrolledClipView(clip)
            }
        } else {
            clip.setBoundsOrigin(origin)
            scrollView.reflectScrolledClipView(clip)
        }
    }

    /// Moves the page by `dy` points straight away. Returns false when it's already at that end.
    @discardableResult
    func scroll(by dy: CGFloat) -> Bool {
        guard scrollView != nil, dy != 0 else { return false }
        let target = min(max(downOffset + dy, 0), maxOffset)
        guard abs(target - downOffset) > 0.01 else { return false }
        setDownOffset(target, animated: false)
        return true
    }

    /// About a screen down (1) or up (-1), animated. Returns false when there's nowhere to go.
    @discardableResult
    func page(_ direction: Int) -> Bool {
        guard let clip else { return false }
        let step = max(clip.bounds.height * 0.8, 120) * CGFloat(direction)
        let target = min(max(downOffset + step, 0), maxOffset)
        guard abs(target - downOffset) > 1 else { return false }
        setDownOffset(target, animated: true)
        return true
    }

    /// Back to the very top, animated.
    func scrollToTop() {
        setDownOffset(0, animated: true)
    }

    /// One frame of the right stick, as on the iPhone.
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

/// An invisible view that tells a `PageScroller` which scroll view it's inside.
struct PageScrollerAnchor: NSViewRepresentable {
    let scroller: PageScroller

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.scroller = scroller
        return view
    }

    func updateNSView(_ nsView: AnchorView, context: Context) {
        nsView.scroller = scroller
        nsView.attach()
    }

    final class AnchorView: NSView {
        weak var scroller: PageScroller?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            attach()
        }

        override func layout() {
            super.layout()
            attach()
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func attach() {
            guard let scroller, window != nil else { return }
            if let current = scroller.scrollView, current.window != nil, isDescendant(of: current) { return }
            if let scrollView = enclosingScrollView {
                scroller.scrollView = scrollView
            }
        }
    }
}
