import SwiftUI
import UIKit
import WebKit

/// What's under the cursor, which decides its shape.
enum BrowserHoverKind: String {
    /// Nothing clickable.
    case arrow = "none"
    /// A link, button or anything else clickable.
    case pointer
    /// A text box.
    case text
}

/// Holds the current tab's web view with the controller cursor on top. It's plain UIKit so the
/// cursor can move every frame without any SwiftUI redraws, and the same view (and its web
/// views) is reused every time the Browser tab opens.
final class BrowserCanvas: UIView {
    private(set) var webView: WKWebView?
    private let cursor = BrowserCursorView()
    private(set) var cursorPoint: CGPoint = .zero
    private var placedCursor = false
    private var hiddenByTouch = false

    /// No controller, no cursor.
    var controllerConnected = false {
        didSet { if controllerConnected != oldValue { updateCursorVisibility(animated: true) } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemBackground
        clipsToBounds = true
        cursor.isUserInteractionEnabled = false
        cursor.alpha = 0
        addSubview(cursor)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ newWebView: WKWebView) {
        guard webView !== newWebView else { return }
        webView?.removeFromSuperview()
        webView = newWebView
        newWebView.frame = bounds
        newWebView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        insertSubview(newWebView, belowSubview: cursor)
        applyBottomInset()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        applyBottomInset()
    }

    /// The page reaches the bottom edge of the screen. Its scroll view gets the home-indicator
    /// strip as a bottom inset, so the end of a page can still scroll up clear of it.
    private func applyBottomInset() {
        guard let scrollView = webView?.scrollView else { return }
        let bottom = safeAreaInsets.bottom
        guard scrollView.contentInset.bottom != bottom else { return }
        scrollView.contentInset.bottom = bottom
        scrollView.verticalScrollIndicatorInsets.bottom = bottom
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        webView?.frame = bounds
        applyBottomInset()
        guard bounds.width > 0, bounds.height > 0 else { return }
        if !placedCursor {
            placedCursor = true
            cursorPoint = CGPoint(x: bounds.midX, y: bounds.height * 0.4)
        }
        cursorPoint = clamp(cursorPoint)
        cursor.center = cursorPoint
    }

    /// Moves the cursor and returns the part of the move that went past an edge.
    func moveCursor(by delta: CGVector) -> CGVector {
        let target = CGPoint(x: cursorPoint.x + delta.dx, y: cursorPoint.y + delta.dy)
        let clamped = clamp(target)
        cursorPoint = clamped
        UIView.performWithoutAnimation { cursor.center = clamped }
        return CGVector(dx: target.x - clamped.x, dy: target.y - clamped.y)
    }

    private func clamp(_ point: CGPoint) -> CGPoint {
        let inset: CGFloat = 2
        return CGPoint(x: min(max(point.x, inset), max(bounds.width - inset, inset)),
                       y: min(max(point.y, inset), max(bounds.height - inset, inset)))
    }

    func setStyle(_ kind: BrowserHoverKind) {
        cursor.setStyle(kind)
    }

    func pulse() {
        cursor.pulse()
    }

    /// The stick or a click brings the cursor back after touch hid it.
    func revealCursor() {
        guard hiddenByTouch else { return }
        hiddenByTouch = false
        updateCursorVisibility(animated: true)
    }

    private func updateCursorVisibility(animated: Bool) {
        let alpha: CGFloat = (controllerConnected && !hiddenByTouch) ? 1 : 0
        guard cursor.alpha != alpha else { return }
        if animated {
            UIView.animate(withDuration: 0.18) { self.cursor.alpha = alpha }
        } else {
            cursor.alpha = alpha
        }
    }

    /// Touching the page hides the cursor until the stick moves again.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if event?.type == .touches, !hiddenByTouch, cursor.alpha > 0 {
            hiddenByTouch = true
            updateCursorVisibility(animated: true)
        }
        return super.hitTest(point, with: event)
    }
}

/// The cursor: an opaque dot that opens into a ring over anything clickable and becomes a text
/// bar over text boxes. White with a dark edge, so it shows on light and dark pages.
private final class BrowserCursorView: UIView {
    private let dot = CAShapeLayer()
    private let ringShadow = CAShapeLayer()
    private let ring = CAShapeLayer()
    private let beam = CAShapeLayer()
    private var style: BrowserHoverKind = .arrow

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 48, height: 48))
        let center = CGPoint(x: 24, y: 24)

        dot.path = UIBezierPath(arcCenter: .zero, radius: 8, startAngle: 0, endAngle: .pi * 2, clockwise: true).cgPath
        dot.position = center
        dot.fillColor = UIColor.white.cgColor
        dot.strokeColor = UIColor.black.withAlphaComponent(0.75).cgColor
        dot.lineWidth = 1.5
        dot.shadowColor = UIColor.black.cgColor
        dot.shadowOpacity = 0.35
        dot.shadowRadius = 3
        dot.shadowOffset = CGSize(width: 0, height: 1)

        let ringPath = UIBezierPath(arcCenter: .zero, radius: 16, startAngle: 0, endAngle: .pi * 2, clockwise: true).cgPath
        ringShadow.path = ringPath
        ringShadow.position = center
        ringShadow.fillColor = UIColor.white.withAlphaComponent(0.16).cgColor
        ringShadow.strokeColor = UIColor.black.withAlphaComponent(0.55).cgColor
        ringShadow.lineWidth = 5.5
        ring.path = ringPath
        ring.position = center
        ring.fillColor = UIColor.clear.cgColor
        ring.strokeColor = UIColor.white.cgColor
        ring.lineWidth = 3

        beam.path = UIBezierPath(roundedRect: CGRect(x: -2.5, y: -13, width: 5, height: 26), cornerRadius: 2.5).cgPath
        beam.position = center
        beam.fillColor = UIColor.white.cgColor
        beam.strokeColor = UIColor.black.withAlphaComponent(0.75).cgColor
        beam.lineWidth = 1.5
        beam.shadowColor = UIColor.black.cgColor
        beam.shadowOpacity = 0.35
        beam.shadowRadius = 3

        for layer in [ringShadow, ring, beam, dot] { self.layer.addSublayer(layer) }
        apply(.arrow, animated: false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setStyle(_ kind: BrowserHoverKind) {
        guard kind != style else { return }
        style = kind
        apply(kind, animated: true)
    }

    private func apply(_ kind: BrowserHoverKind, animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(0.14)
        switch kind {
        case .arrow:
            dot.opacity = 1
            dot.transform = CATransform3DIdentity
            ring.opacity = 0
            ringShadow.opacity = 0
            ring.transform = CATransform3DMakeScale(0.5, 0.5, 1)
            ringShadow.transform = ring.transform
            beam.opacity = 0
        case .pointer:
            dot.opacity = 1
            dot.transform = CATransform3DMakeScale(0.45, 0.45, 1)
            ring.opacity = 1
            ringShadow.opacity = 1
            ring.transform = CATransform3DIdentity
            ringShadow.transform = CATransform3DIdentity
            beam.opacity = 0
        case .text:
            dot.opacity = 0
            ring.opacity = 0
            ringShadow.opacity = 0
            beam.opacity = 1
        }
        CATransaction.commit()
    }

    /// A quick press-in for clicks.
    func pulse() {
        let animation = CAKeyframeAnimation(keyPath: "transform.scale")
        animation.values = [1, 0.72, 1]
        animation.keyTimes = [0, 0.35, 1]
        animation.duration = 0.22
        layer.add(animation, forKey: "pulse")
    }
}

struct BrowserCanvasView: UIViewRepresentable {
    let canvas: BrowserCanvas

    func makeUIView(context: Context) -> BrowserCanvas { canvas }
    func updateUIView(_ uiView: BrowserCanvas, context: Context) {}
}
