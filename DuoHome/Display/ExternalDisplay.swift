import AVFoundation
import Combine
import ObjectiveC
import SwiftUI
import UIKit

/// A TV or the XREAL One Pro (Phase 17b). While one is connected and DuoHome is in front, the
/// display gets its own window with DuoHome's screen at the display's size, and the iPhone's
/// window switches to a nearly-black status screen, so only one copy of DuoHome's screen answers
/// the controller.
///
/// iOS 27 hands an app the display's scene only after it registers a scene accessory on a view
/// controller of its main window. DuoHome is built with the iOS 26.5 SDK (and marked as 27.1 so
/// it fills the Duo), which doesn't have that call, so it's made through the Objective-C runtime
/// when the class is there. On iOS 26 the system connects the scene by itself and AppDelegate
/// hands it to `ExternalDisplaySceneDelegate`.
@MainActor
final class ExternalDisplay: ObservableObject {
    static let shared = ExternalDisplay()

    static let useKey = "display.useExternal"

    /// The display's scene, while one is connected.
    @Published private(set) var scene: UIWindowScene?
    /// What's connected: its name (from the audio route), resolution and refresh rate.
    @Published private(set) var info: DisplayInfo?
    /// DuoHome's window is up on the display.
    @Published private(set) var hasWindow = false
    /// "Tap to show DuoHome here instead": the iPhone has DuoHome (the display shows a card)
    /// until you move it back or unplug.
    @Published private(set) var onPhoneInstead = false
    /// Settings › Display › Use the display for DuoHome. Off, iOS mirrors the iPhone.
    @Published var enabled: Bool {
        didSet {
            guard enabled != oldValue else { return }
            UserDefaults.standard.set(enabled, forKey: Self.useKey)
            applyEnabled()
        }
    }

    /// Which window has RootView right now. Moving DuoHome between them is done one side at a
    /// time (the one giving it up first, the other a moment later), so the shared players and
    /// the Browser's page are never in two windows at once.
    @Published private(set) var phoneShowsDuoHome = true
    @Published private(set) var displayShowsDuoHome = false

    /// A display is connected and DuoHome could use it.
    var isConnected: Bool { scene != nil }
    /// DuoHome's screen is on the display; the iPhone shows the nearly-black screen.
    var isShowingOnDisplay: Bool { scene != nil && hasWindow && !onPhoneInstead }

    /// The display's name for sentences: "LG TV", "XREAL One Pro", or "your display".
    var displayName: String { info?.displayName ?? "your display" }

    /// Whether the iOS 27 scene accessory call was found and made.
    private(set) var usesSceneAccessory = false

    private var window: UIWindow?
    private weak var host: UIViewController?
    private var registration: AnyObject?
    private var idleHeld = false
    private var leftAt: Date?
    private var moveGeneration = 0
    private var bag = Set<AnyCancellable>()

    private init() {
        enabled = UserDefaults.standard.object(forKey: Self.useKey) as? Bool ?? true
        NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .sink { [weak self] _ in
                Task { @MainActor in self?.refreshInfo() }
            }
            .store(in: &bag)
    }

    // MARK: Scene accessory (iOS 27)

    /// Registers the external-display accessory on the iPhone window's root view controller.
    /// Safe to call again; it only registers once per controller.
    func register(on controller: UIViewController) {
        host = controller
        guard enabled else { return }
        guard registration == nil else { return }
        guard let accessoryClass = NSClassFromString("UISceneAccessory") else { return }   // iOS 26
        let make = NSSelectorFromString("externalNonInteractiveSceneAccessoryWithConfiguration:")
        let register = NSSelectorFromString("registerSceneAccessory:")
        guard class_getClassMethod(accessoryClass, make) != nil, controller.responds(to: register) else { return }
        let configuration = Self.sceneConfiguration()
        guard let accessory = (accessoryClass as AnyObject).perform(make, with: configuration)?.takeUnretainedValue(),
              let made = controller.perform(register, with: accessory)?.takeUnretainedValue() else { return }
        // Enabled is the default; set it anyway, as Apple's forum answers do.
        if let object = made as? NSObject, object.responds(to: NSSelectorFromString("setEnabled:")) {
            object.setValue(true, forKey: "enabled")
        }
        registration = made
        usesSceneAccessory = true
    }

    private func unregister() {
        guard let registration else { return }
        let unregister = NSSelectorFromString("unregisterSceneAccessory:")
        if let host, host.responds(to: unregister) {
            _ = host.perform(unregister, with: registration)
        }
        self.registration = nil
    }

    /// The scene the display gets: DuoHome's own scene delegate attaches the window. No name, so
    /// iOS doesn't look for one in Info.plist (the delegate is set here).
    static func sceneConfiguration() -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: .windowExternalDisplayNonInteractive)
        configuration.delegateClass = ExternalDisplaySceneDelegate.self
        return configuration
    }

    // MARK: Connecting

    func attach(_ scene: UIWindowScene) {
        self.scene = scene
        // Coming straight back (iOS can drop the scene for a moment while something covers the
        // iPhone's window) keeps "show it here instead"; a new connection starts on the display.
        if let leftAt, Date().timeIntervalSince(leftAt) > 5 { onPhoneInstead = false }
        leftAt = nil
        refreshInfo()
        if enabled { makeWindow() }
        settle()
    }

    func detach(_ scene: UIScene) {
        guard scene === self.scene else { return }
        removeWindow()
        self.scene = nil
        info = nil
        leftAt = Date()
        settle()
    }

    private func makeWindow() {
        guard let scene, window == nil else { return }
        let root = ExternalRoot().withAppObjects(AppObjects.shared)
        let controller = UIHostingController(rootView: root)
        controller.view.backgroundColor = .black
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.backgroundColor = .black
        // Visible but never key: the iPhone's window keeps the keyboard and sheets.
        window.isHidden = false
        self.window = window
        hasWindow = true
        AppearanceApplier.applyStored()
    }

    private func removeWindow() {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        hasWindow = false
    }

    private func applyEnabled() {
        if enabled {
            if let host { register(on: host) }
            if scene != nil { makeWindow() }
        } else {
            unregister()
            removeWindow()
            onPhoneInstead = false
        }
        settle()
    }

    // MARK: Which screen has DuoHome

    /// The iPhone's "Tap to show DuoHome here instead" (or Settings › Display, or the Guide).
    func showOnPhone() {
        guard isShowingOnDisplay else { return }
        onPhoneInstead = true
        settle()
        Haptics.select()
    }

    /// Back to the display (the Guide on the iPhone, or Settings › Display).
    func showOnDisplay() {
        guard scene != nil else { return }
        if !enabled { enabled = true }
        if window == nil { makeWindow() }
        onPhoneInstead = false
        settle()
        Haptics.select()
    }

    /// Hands RootView to the window that should have it: the other window lets go now, this one
    /// takes it a moment later.
    private func settle() {
        moveGeneration += 1
        let generation = moveGeneration
        let toDisplay = isShowingOnDisplay
        if toDisplay {
            if phoneShowsDuoHome { phoneShowsDuoHome = false }
        } else {
            if displayShowsDuoHome { displayShowsDuoHome = false }
        }
        updateIdleTimer()
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard let self, self.moveGeneration == generation else { return }
            if toDisplay {
                if !self.displayShowsDuoHome { self.displayShowsDuoHome = true }
            } else {
                if !self.phoneShowsDuoHome { self.phoneShowsDuoHome = true }
            }
        }
    }

    /// The iPhone doesn't auto-lock while DuoHome is on a display (the controller is all you
    /// touch, and the phone's screen is nearly black anyway).
    private func updateIdleTimer() {
        let hold = isShowingOnDisplay
        guard hold != idleHeld else { return }
        idleHeld = hold
        UIApplication.shared.isIdleTimerDisabled = hold
    }

    // MARK: What's connected

    func refreshInfo() {
        guard let scene else {
            info = nil
            return
        }
        let screen = scene.screen
        let pixels = screen.currentMode?.size
            ?? CGSize(width: screen.bounds.width * screen.scale, height: screen.bounds.height * screen.scale)
        let output = Self.routeOutput()
        let next = DisplayInfo(name: output?.name, port: output?.port, pixels: pixels, fps: screen.maximumFramesPerSecond)
        if next != info { info = next }
    }

    /// The display's name comes from where the sound goes: an HDMI TV reports its own name
    /// ("LG TV"), AirPlay the Apple TV's, and USB-C glasses usually theirs.
    private static func routeOutput() -> (name: String, port: String)? {
        let video: Set<String> = ["HDMIOutput", "DisplayPort", "AirPlay", "USBAudio"]
        for output in AVAudioSession.sharedInstance().currentRoute.outputs where video.contains(output.portType.rawValue) {
            let name = output.portName.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { return (name, output.portType.rawValue) }
        }
        return nil
    }
}

/// A connected display, for Settings › Display, the header and the iPhone's status line.
struct DisplayInfo: Equatable {
    var name: String?
    var port: String?
    var pixels: CGSize
    var fps: Int

    var isGlasses: Bool {
        guard let name = name?.lowercased() else { return false }
        return name.contains("xreal") || name.contains("nreal") || name.contains("glasses")
    }

    var isAirPlay: Bool { port == "AirPlay" }

    var displayName: String {
        if let name { return name }
        return isAirPlay ? "AirPlay" : "your display"
    }

    var symbol: String {
        if isGlasses { return "eyeglasses" }
        if isAirPlay { return "airplayvideo" }
        return "tv"
    }

    var resolutionText: String { "\(Int(pixels.width)) × \(Int(pixels.height))" }

    /// "4K", "1440p", "1080p".
    var shortResolution: String {
        let height = Int(min(pixels.width, pixels.height))
        if height >= 2160 { return "4K" }
        return "\(height)p"
    }
}

/// The display's scene: puts DuoHome's window on it, and lets go when it's unplugged.
final class ExternalDisplaySceneDelegate: UIResponder, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        ExternalDisplay.shared.attach(windowScene)
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        ExternalDisplay.shared.detach(scene)
    }
}

/// Registers the scene accessory from the iPhone window's root view controller once it's on
/// screen. Sits invisibly behind the iPhone's content.
struct SceneAccessoryHost: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            ExternalDisplay.shared.register(on: view.window?.rootViewController ?? self)
        }
    }
}
