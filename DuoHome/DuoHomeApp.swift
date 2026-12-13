import SwiftUI
import UIKit

@main
struct DuoHomeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = LibraryStore()
    @StateObject private var controller = ControllerInput()
    @StateObject private var discord = DiscordWeb()
    @StateObject private var nav = NavState()
    @StateObject private var media = MediaLibrary()
    @StateObject private var music = MusicController()
    @StateObject private var browser = BrowserModel()
    @StateObject private var liveTV = LiveTVStore()

    init() {
        // A restore chosen in Settings › Backup goes in now, before the library, settings and
        // everything else load (Phase 16a).
        BackupManager.applyPendingRestore()
        UIDevice.current.isBatteryMonitoringEnabled = true
        // Posters, backdrops and cast photos are cached on disk so browsing stays fast.
        URLCache.shared = URLCache(memoryCapacity: 64 * 1024 * 1024, diskCapacity: 600 * 1024 * 1024)
    }

    var body: some Scene {
        WindowGroup {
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
                // Light / Dark / Match System is applied to the window by RootView (see Theme.swift).
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
                .onOpenURL { url in
                    // duohome:// just brings the launcher to the front (handy for Shortcuts automations).
                    // A .duotheme file opened from Files or Messages is added to the saved themes.
                    if url.isFileURL {
                        ThemeFiles.openShared(url, nav: nav)
                    }
                }
        }
    }
}

/// Only here for downloads: iOS wakes DuoHome when background downloads finish while it isn't
/// running, and the download session has to be told so it can wrap up.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        guard identifier == Downloads.sessionID else {
            completionHandler()
            return
        }
        Downloads.shared.backgroundCompletion = completionHandler
        Downloads.shared.wake()
    }
}
