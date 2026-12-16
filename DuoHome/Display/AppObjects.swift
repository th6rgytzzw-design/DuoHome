import SwiftUI

/// DuoHome's shared stores, made once (Phase 17). The iPhone's window and a TV's window show the
/// same library, settings, players and navigation, so they come from here rather than from
/// `@StateObject`s that would belong to one window.
@MainActor
final class AppObjects {
    static let shared = AppObjects()

    let store = LibraryStore()
    let controller = ControllerInput()
    let discord = DiscordWeb()
    let nav = NavState()
    let media = MediaLibrary()
    let music = MusicController()
    let browser = BrowserModel()
    let liveTV = LiveTVStore()

    private init() {}
}

extension View {
    /// Everything RootView and its tabs read from the environment.
    @MainActor
    func withAppObjects(_ objects: AppObjects) -> some View {
        environmentObject(objects.store)
            .environmentObject(objects.controller)
            .environmentObject(objects.discord)
            .environmentObject(objects.nav)
            .environmentObject(objects.media)
            .environmentObject(objects.music)
            .environmentObject(objects.browser)
            .environmentObject(objects.liveTV)
            .environmentObject(objects.liveTV.player)
    }
}
