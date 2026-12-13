import AppKit
import Combine
import SwiftUI
import WebKit

/// DuoHome for Mac: the same RootView and stores as the iPhone app, in a Mac window that can go
/// full screen, with menus and keyboard keys for every controller button.
@main
struct DuoHomeMacApp: App {
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate
    @StateObject private var store = LibraryStore()
    @StateObject private var controller = ControllerInput()
    @StateObject private var discord = DiscordWeb()
    @StateObject private var nav = NavState()
    @StateObject private var media = MediaLibrary()
    @StateObject private var music = MusicController()
    @StateObject private var browser = BrowserModel()
    @StateObject private var liveTV = LiveTVStore()

    init() {
        // Posters, backdrops and cast photos are cached on disk so browsing stays fast.
        URLCache.shared = URLCache(memoryCapacity: 64 * 1024 * 1024, diskCapacity: 600 * 1024 * 1024)
        _ = MacLaunchWatcher.shared
    }

    var body: some Scene {
        WindowGroup("DuoHome") {
            RootView()
                .environmentObject(store)
                .environmentObject(controller)
                .environmentObject(discord)
                .environmentObject(nav)
                .environmentObject(media)
                .environmentObject(music)
                .environmentObject(browser)
                .environmentObject(liveTV)
                .environmentObject(liveTV.player)
                .frame(minWidth: 1100, minHeight: 700)
                .background(MacWindowConfigurator())
                .onAppear { MacKeyboard.shared.start(controller: controller) }
                .onOpenURL { url in
                    // duohome:// just brings DuoHome to the front. A .duotheme file is added to the themes.
                    if url.isFileURL {
                        ThemeFiles.openShared(url, nav: nav)
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { nav.showSettings = true }
                    .keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(replacing: .newItem) {
                Button("Add Games…") { nav.openAddApps(for: nav.currentGamesShelf) }
                    .keyboardShortcut("n", modifiers: .command)
            }
            CommandMenu("Go") {
                ForEach(Array(AppSection.shown.enumerated()), id: \.element) { index, section in
                    Button(section.title) {
                        withAnimation(.easeInOut(duration: 0.25)) { nav.section = section }
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                }
                Divider()
                Button("Show Guide") { nav.openGuide() }
                    .keyboardShortcut("g", modifiers: .command)
                Button("Search") { controller.events.send(.r3) }
                    .keyboardShortcut("f", modifiers: .command)
                Button("Discord") { nav.showDiscord = true }
                    .keyboardShortcut("d", modifiers: .command)
            }
        }
    }
}

final class MacAppDelegate: NSObject, NSApplicationDelegate {
    /// DuoHome is the whole app: closing its window quits it, like a console app.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

// MARK: - The window

/// Sets up the window once it exists: a clear title bar, full screen allowed, and full screen at
/// launch when Settings › This Mac › "Open DuoHome in full screen" is on.
struct MacWindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { WindowWatcher() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class WindowWatcher: NSView {
        private var configured = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, !configured else { return }
            configured = true
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.collectionBehavior.insert(.fullScreenPrimary)
            window.tabbingMode = .disallowed
            if MacPrefs.flag(MacPrefs.opensFullScreen), !window.styleMask.contains(.fullScreen) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    if !window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
                }
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

// MARK: - Keyboard and mouse

/// Turns keys into controller buttons, so everything the controller does works from the keyboard
/// too. Text boxes and open sheets (Settings, the tile editor) keep their keys for typing; Escape
/// always goes back.
final class MacKeyboard {
    static let shared = MacKeyboard()

    private weak var controller: ControllerInput?
    private var keyMonitor: Any?
    private var mouseMonitor: Any?

    func start(controller: ControllerInput) {
        self.controller = controller
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let button = self.button(for: event) else { return event }
            self.controller?.events.send(button)
            return nil
        }
        // The mouse's back button goes back, like B.
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) { [weak self] event in
            guard event.buttonNumber == 3 else { return event }
            self?.controller?.events.send(.b)
            return nil
        }
    }

    /// Typing in a text box, or a sheet (Settings, the editor) is in front.
    private var keysBelongToText: Bool {
        guard let window = NSApp.keyWindow else { return true }
        if window.sheetParent != nil || !window.sheets.isEmpty { return true }
        return window.firstResponder is NSText
    }

    /// A web page (the Browser, Discord) has the keyboard: it gets every key, Escape included.
    private var keysBelongToWebPage: Bool {
        var view = NSApp.keyWindow?.firstResponder as? NSView
        while let current = view {
            if current is WKWebView { return true }
            view = current.superview
        }
        return false
    }

    private func button(for event: NSEvent) -> PadButton? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if keysBelongToWebPage { return nil }
        if event.keyCode == 53 { return .b }   // Escape
        if keysBelongToText { return nil }
        // Control-Tab and Control-Shift-Tab switch tabs (L2 / R2).
        if event.keyCode == 48, flags.contains(.control) {
            return flags.contains(.shift) ? .l2 : .r2
        }
        // Command shortcuts belong to the menus.
        if flags.contains(.command) || flags.contains(.control) || flags.contains(.option) { return nil }
        switch event.keyCode {
        case 126: return .up
        case 125: return .down
        case 123: return .left
        case 124: return .right
        case 36, 76, 49: return .a          // Return, Enter, Space
        case 51: return .b                  // Delete
        default: break
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "x": return .x
        case "y": return .y
        case "[": return .l1
        case "]": return .r1
        case "g": return .menu
        default: return nil
        }
    }
}
