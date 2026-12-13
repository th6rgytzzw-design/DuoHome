import AppKit
import SwiftUI
import WebKit

// The Mac's version of Browser/BrowserCanvas.swift: the current tab's web view with the
// controller cursor on top, as plain AppKit so the cursor moves every frame without SwiftUI
// redraws. It's flipped, so points run from the top left like on the iPhone and the page script
// gets the same coordinates.

/// What's under the cursor, which decides its shape.
enum BrowserHoverKind: String {
    /// Nothing clickable.
    case arrow = "none"
    /// A link, button or anything else clickable.
    case pointer
    /// A text box.
    case text
}

final class BrowserCanvas: NSView {
    private(set) var webView: WKWebView?
    private let cursor = BrowserCursorView()
    private(set) var cursorPoint: CGPoint = .zero
    private var placedCursor = false
    /// The mouse moved: the controller cursor hides until the stick moves again.
    private var hiddenByMouse = false

    /// No controller, no cursor.
    var controllerConnected = false {
        didSet { if controllerConnected != oldValue { updateCursorVisibility(animated: true) } }
    }

    override var isFlipped: Bool { true }

    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        layer?.masksToBounds = true
        cursor.alphaValue = 0
        addSubview(cursor)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ newWebView: WKWebView) {
        guard webView !== newWebView else { return }
        webView?.removeFromSuperview()
        webView = newWebView
        newWebView.frame = bounds
        newWebView.autoresizingMask = [.width, .height]
        addSubview(newWebView, positioned: .below, relativeTo: cursor)
    }

    override func layout() {
        super.layout()
        webView?.frame = bounds
        guard bounds.width > 0, bounds.height > 0 else { return }
        if !placedCursor {
            placedCursor = true
            cursorPoint = CGPoint(x: bounds.midX, y: bounds.height * 0.4)
        }
        cursorPoint = clamp(cursorPoint)
        place()
    }

    /// Moves the cursor and returns the part of the move that went past an edge.
    func moveCursor(by delta: CGVector) -> CGVector {
        if hiddenByMouse { revealCursor() }
        let target = CGPoint(x: cursorPoint.x + delta.dx, y: cursorPoint.y + delta.dy)
        let clamped = clamp(target)
        cursorPoint = clamped
        place()
        return CGVector(dx: target.x - clamped.x, dy: target.y - clamped.y)
    }

    private func place() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cursor.frame = CGRect(x: cursorPoint.x - 24, y: cursorPoint.y - 24, width: 48, height: 48)
        CATransaction.commit()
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

    /// The stick or a click brings the cursor back after the mouse hid it.
    func revealCursor() {
        guard hiddenByMouse else { return }
        hiddenByMouse = false
        updateCursorVisibility(animated: true)
    }

    private func updateCursorVisibility(animated: Bool) {
        let alpha: CGFloat = (controllerConnected && !hiddenByMouse) ? 1 : 0
        guard cursor.alphaValue != alpha else { return }
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                cursor.animator().alphaValue = alpha
            }
        } else {
            cursor.alphaValue = alpha
        }
    }

    // Moving the real mouse over the page hides the controller cursor.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard !hiddenByMouse, cursor.alphaValue > 0 else { return }
        hiddenByMouse = true
        updateCursorVisibility(animated: true)
    }

    /// The controller cursor never takes mouse clicks.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === cursor ? webView : hit
    }
}

/// The cursor: an opaque dot that opens into a ring over anything clickable and becomes a text
/// bar over text boxes. White with a dark edge, so it shows on light and dark pages.
private final class BrowserCursorView: NSView {
    private let dot = CAShapeLayer()
    private let ringShadow = CAShapeLayer()
    private let ring = CAShapeLayer()
    private let beam = CAShapeLayer()
    private var style: BrowserHoverKind = .arrow

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 48, height: 48))
        wantsLayer = true
        let center = CGPoint(x: 24, y: 24)
        let white = NSColor.white.cgColor
        let edge = NSColor.black.withAlphaComponent(0.75).cgColor

        dot.path = CGPath(ellipseIn: CGRect(x: -8, y: -8, width: 16, height: 16), transform: nil)
        dot.position = center
        dot.fillColor = white
        dot.strokeColor = edge
        dot.lineWidth = 1.5
        dot.shadowColor = NSColor.black.cgColor
        dot.shadowOpacity = 0.35
        dot.shadowRadius = 3
        dot.shadowOffset = CGSize(width: 0, height: 1)

        let ringPath = CGPath(ellipseIn: CGRect(x: -16, y: -16, width: 32, height: 32), transform: nil)
        ringShadow.path = ringPath
        ringShadow.position = center
        ringShadow.fillColor = NSColor.white.withAlphaComponent(0.16).cgColor
        ringShadow.strokeColor = NSColor.black.withAlphaComponent(0.55).cgColor
        ringShadow.lineWidth = 5.5
        ring.path = ringPath
        ring.position = center
        ring.fillColor = NSColor.clear.cgColor
        ring.strokeColor = white
        ring.lineWidth = 3

        beam.path = CGPath(roundedRect: CGRect(x: -2.5, y: -13, width: 5, height: 26),
                           cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)
        beam.position = center
        beam.fillColor = white
        beam.strokeColor = edge
        beam.lineWidth = 1.5
        beam.shadowColor = NSColor.black.cgColor
        beam.shadowOpacity = 0.35
        beam.shadowRadius = 3

        for shape in [ringShadow, ring, beam, dot] { layer?.addSublayer(shape) }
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
        for shape in [ringShadow, ring, beam, dot] { shape.add(animation, forKey: "pulse") }
    }
}

struct BrowserCanvasView: NSViewRepresentable {
    let canvas: BrowserCanvas

    func makeNSView(context: Context) -> BrowserCanvas { canvas }
    func updateNSView(_ nsView: BrowserCanvas, context: Context) {}
}
