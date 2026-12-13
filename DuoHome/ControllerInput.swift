import Combine
import Foundation
import GameController
import QuartzCore
#if os(macOS)
import AppKit
#endif

enum PadButton: Hashable {
    case up, down, left, right
    case a, b, x, y
    case l1, r1, l2, r2
    case l3, r3          // clicking the left / right stick
    case menu, options
}

/// Both sticks, read once per screen refresh. x is right, y is down, each from -1 to 1.
struct AnalogFrame {
    var left: CGVector
    var right: CGVector
    /// Seconds since the previous frame.
    var dt: CFTimeInterval
}

/// Turns any MFi / Xbox / PlayStation / Backbone-style controller into a stream of button presses,
/// with key-repeat when a direction is held (d-pad or left stick).
///
/// It can also stream both sticks every frame (`analog`), for things that need a continuous
/// position rather than steps, like the Browser's cursor. While that's on, the left stick only
/// feeds the stream and stops sending up/down/left/right; the d-pad still does.
///
/// Pages that only need the right stick (movie and show pages scroll with it) use
/// `rightStick` instead, which leaves the left stick and d-pad sending directions as normal.
///
/// Buttons in `holdButtons` act on release instead of on press: a short press still arrives on
/// `events` when it's let go, and holding one for `holdDuration` sends it on `holds` instead
/// (the Browser's "hold B to leave", where a quick B goes back a page).
final class ControllerInput: ObservableObject {
    @Published private(set) var controllerName: String?
    let events = PassthroughSubject<PadButton, Never>()
    /// Buttons from `holdButtons` that were held down for `holdDuration`.
    let holds = PassthroughSubject<PadButton, Never>()
    /// Buttons that wait for release (or a hold) instead of acting the moment they're pressed.
    var holdButtons: Set<PadButton> = []
    let holdDuration: TimeInterval = 0.6
    private var holding: PadButton?
    private var holdFired = false
    private var holdTimer: Timer?
    /// Stick values every frame while `setAnalogCapture(true)` is on.
    let analog = PassthroughSubject<AnalogFrame, Never>()
    private(set) var leftStickCaptured = false
    /// Stick values every frame while `setRightStickStream(true)` is on. Only the right stick is
    /// meant to be read from it; the left stick keeps sending directions.
    let rightStick = PassthroughSubject<AnalogFrame, Never>()
    private(set) var rightStickStreaming = false
    private var displayLink: CADisplayLink?
    private var lastFrame: CFTimeInterval = 0

    private var heldDirection: PadButton?
    private var repeatTimer: Timer?
    private var observers: [NSObjectProtocol] = []

    private let stickThreshold: Float = 0.5
    private let repeatDelay: TimeInterval = 0.38
    private let repeatInterval: TimeInterval = 0.09

    init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] note in
            guard let controller = note.object as? GCController else { return }
            self?.attach(controller)
        })
        observers.append(center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        })
        for controller in GCController.controllers() {
            attach(controller)
        }
        refresh()
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        repeatTimer?.invalidate()
        holdTimer?.invalidate()
        displayLink?.invalidate()
    }

    // MARK: Analog stream

    /// Starts or stops the per-frame stick stream, and hands the left stick to it.
    func setAnalogCapture(_ on: Bool) {
        guard on != leftStickCaptured else { return }
        leftStickCaptured = on
        updateDisplayLink()
        // A stick that was already held starts or stops counting as a direction.
        if let pad = currentPad {
            directionChanged(pad)
        } else {
            heldDirection = nil
            stopRepeat()
        }
    }

    /// Starts or stops the right-stick-only stream (`rightStick`). The left stick and d-pad
    /// carry on sending directions.
    func setRightStickStream(_ on: Bool) {
        guard on != rightStickStreaming else { return }
        rightStickStreaming = on
        updateDisplayLink()
    }

    /// One display link serves both streams; it runs while either is on.
    private func updateDisplayLink() {
        let wanted = leftStickCaptured || rightStickStreaming
        if wanted, displayLink == nil {
            lastFrame = 0
            #if os(iOS)
            let link = CADisplayLink(target: DisplayLinkTarget { [weak self] link in self?.frame(link) },
                                     selector: #selector(DisplayLinkTarget.tick(_:)))
            #else
            // The Mac makes display links from a screen.
            guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
            let link = screen.displayLink(target: DisplayLinkTarget { [weak self] link in self?.frame(link) },
                                          selector: #selector(DisplayLinkTarget.tick(_:)))
            #endif
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            displayLink = link
        } else if !wanted, let link = displayLink {
            link.invalidate()
            displayLink = nil
        }
    }

    private var currentPad: GCExtendedGamepad? {
        GCController.current?.extendedGamepad
            ?? GCController.controllers().lazy.compactMap { $0.extendedGamepad }.first
    }

    private func frame(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = lastFrame == 0 ? link.duration : min(now - lastFrame, 0.05)
        lastFrame = now
        guard let pad = currentPad else { return }
        let left = CGVector(dx: CGFloat(pad.leftThumbstick.xAxis.value), dy: CGFloat(-pad.leftThumbstick.yAxis.value))
        let right = CGVector(dx: CGFloat(pad.rightThumbstick.xAxis.value), dy: CGFloat(-pad.rightThumbstick.yAxis.value))
        let values = AnalogFrame(left: left, right: right, dt: dt)
        if leftStickCaptured { analog.send(values) }
        if rightStickStreaming { rightStick.send(values) }
    }

    private func refresh() {
        let pads = GCController.controllers().filter { $0.extendedGamepad != nil }
        controllerName = pads.first.map { $0.vendorName ?? "Controller" }
        if pads.isEmpty {
            heldDirection = nil
            stopRepeat()
            cancelHold()
        }
    }

    private func attach(_ controller: GCController) {
        guard let pad = controller.extendedGamepad else { return }
        controller.handlerQueue = .main

        pad.dpad.valueChangedHandler = { [weak self, weak pad] _, _, _ in
            guard let pad else { return }
            self?.directionChanged(pad)
        }
        pad.leftThumbstick.valueChangedHandler = { [weak self, weak pad] _, _, _ in
            guard let pad else { return }
            self?.directionChanged(pad)
        }

        bind(pad.buttonA, to: .a)
        bind(pad.buttonB, to: .b)
        bind(pad.buttonX, to: .x)
        bind(pad.buttonY, to: .y)
        bind(pad.leftShoulder, to: .l1)
        bind(pad.rightShoulder, to: .r1)
        bind(pad.leftTrigger, to: .l2)
        bind(pad.rightTrigger, to: .r2)
        bind(pad.buttonMenu, to: .menu)
        #if os(macOS)
        // On the Mac the PS / Xbox / home button opens the Guide too, instead of the Games app,
        // while DuoHome is in front.
        if let home = pad.buttonHome {
            home.preferredSystemGestureState = .disabled
            bind(home, to: .menu)
        }
        #endif
        if let options = pad.buttonOptions {
            bind(options, to: .options)
        }
        if let leftStick = pad.leftThumbstickButton {
            bind(leftStick, to: .l3)
        }
        if let rightStick = pad.rightThumbstickButton {
            bind(rightStick, to: .r3)
        }
        refresh()
    }

    private func bind(_ button: GCControllerButtonInput, to id: PadButton) {
        button.pressedChangedHandler = { [weak self] _, _, pressed in
            self?.buttonChanged(id, pressed: pressed)
        }
    }

    private func buttonChanged(_ id: PadButton, pressed: Bool) {
        if pressed {
            if holdButtons.contains(id) {
                beginHold(id)
            } else {
                events.send(id)
            }
        } else if holding == id {
            endHold()
        }
    }

    // MARK: Press and hold

    private func beginHold(_ id: PadButton) {
        cancelHold()
        holding = id
        holdFired = false
        let timer = Timer(timeInterval: holdDuration, repeats: false) { [weak self] _ in
            guard let self, self.holding == id else { return }
            self.holdFired = true
            self.holds.send(id)
        }
        RunLoop.main.add(timer, forMode: .common)
        holdTimer = timer
    }

    /// Let go: a short press counts as a normal press; a hold already sent its event.
    private func endHold() {
        guard let id = holding else { return }
        let fired = holdFired
        cancelHold()
        if !fired { events.send(id) }
    }

    private func cancelHold() {
        holdTimer?.invalidate()
        holdTimer = nil
        holding = nil
        holdFired = false
    }

    // MARK: Directions with key repeat

    private func direction(of pad: GCExtendedGamepad) -> PadButton? {
        var x = pad.dpad.xAxis.value
        var y = pad.dpad.yAxis.value
        if x == 0 && y == 0 && !leftStickCaptured {
            x = pad.leftThumbstick.xAxis.value
            y = pad.leftThumbstick.yAxis.value
        }
        guard max(abs(x), abs(y)) > stickThreshold else { return nil }
        if abs(x) >= abs(y) { return x > 0 ? .right : .left }
        return y > 0 ? .up : .down
    }

    private func directionChanged(_ pad: GCExtendedGamepad) {
        let newDirection = direction(of: pad)
        guard newDirection != heldDirection else { return }
        heldDirection = newDirection
        stopRepeat()
        guard let dir = newDirection else { return }

        events.send(dir)
        let delay = Timer(timeInterval: repeatDelay, repeats: false) { [weak self] _ in
            self?.startRepeating(dir)
        }
        RunLoop.main.add(delay, forMode: .common)
        repeatTimer = delay
    }

    private func startRepeating(_ dir: PadButton) {
        guard heldDirection == dir else { return }
        let timer = Timer(timeInterval: repeatInterval, repeats: true) { [weak self] _ in
            guard let self, self.heldDirection == dir else { return }
            self.events.send(dir)
        }
        RunLoop.main.add(timer, forMode: .common)
        repeatTimer = timer
    }

    private func stopRepeat() {
        repeatTimer?.invalidate()
        repeatTimer = nil
    }
}

/// CADisplayLink keeps a strong reference to its target, so it gets this small object instead of
/// the controller.
private final class DisplayLinkTarget: NSObject {
    let onTick: (CADisplayLink) -> Void
    init(_ onTick: @escaping (CADisplayLink) -> Void) { self.onTick = onTick }
    @objc func tick(_ link: CADisplayLink) { onTick(link) }
}
