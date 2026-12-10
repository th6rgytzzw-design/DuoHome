import Combine
import Foundation
import GameController

enum PadButton: Equatable {
    case up, down, left, right
    case a, b, x, y
    case l1, r1, l2, r2
    case l3, r3          // clicking the left / right stick
    case menu, options
}

/// Turns any MFi / Xbox / PlayStation / Backbone-style controller into a stream of button presses,
/// with key-repeat when a direction is held (d-pad or left stick).
final class ControllerInput: ObservableObject {
    @Published private(set) var controllerName: String?
    let events = PassthroughSubject<PadButton, Never>()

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
    }

    private func refresh() {
        let pads = GCController.controllers().filter { $0.extendedGamepad != nil }
        controllerName = pads.first.map { $0.vendorName ?? "Controller" }
        if pads.isEmpty {
            heldDirection = nil
            stopRepeat()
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
            if pressed { self?.events.send(id) }
        }
    }

    // MARK: Directions with key repeat

    private func direction(of pad: GCExtendedGamepad) -> PadButton? {
        var x = pad.dpad.xAxis.value
        var y = pad.dpad.yAxis.value
        if x == 0 && y == 0 {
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
