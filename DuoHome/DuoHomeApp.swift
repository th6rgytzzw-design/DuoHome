import SwiftUI
import UIKit

@main
struct DuoHomeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    /// The stores are shared with a TV's window (Phase 17b), so they're made once in AppObjects
    /// rather than owned by this window.
    private var objects: AppObjects { AppObjects.shared }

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
            PhoneRoot()
                .withAppObjects(objects)
                // Light / Dark / Match System is applied to the windows by AppLifecycleHooks (see Theme.swift).
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
                .onOpenURL { url in
                    // duohome:// just brings the launcher to the front (handy for Shortcuts automations).
                    // A .duotheme file opened from Files or Messages is added to the saved themes.
                    if url.isFileURL {
                        ThemeFiles.openShared(url, nav: objects.nav)
                    }
                }
        }
    }
}

/// Downloads: iOS wakes DuoHome when background downloads finish while it isn't running, and the
/// download session has to be told so it can wrap up. External displays (Phase 17b): on iOS 26
/// the system connects a TV's scene by itself and asks here which delegate takes it.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if connectingSceneSession.role == .windowExternalDisplayNonInteractive {
            return ExternalDisplay.sceneConfiguration()
        }
        // The iPhone's own window: SwiftUI's WindowGroup, as before.
        return UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
    }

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
