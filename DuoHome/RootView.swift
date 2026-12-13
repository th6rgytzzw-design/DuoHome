import Combine
import SwiftUI
import UIKit

/// The shell around every section: header, section tabs, shared backdrop, Guide, sheets,
/// and routing of controller presses.
struct RootView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var controller: ControllerInput
    @EnvironmentObject private var discord: DiscordWeb
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var media: MediaLibrary
    @EnvironmentObject private var music: MusicController
    @EnvironmentObject private var browser: BrowserModel
    @EnvironmentObject private var liveTV: LiveTVStore
    @EnvironmentObject private var live: LivePlayer
    @AppStorage("profileName") private var profileName = "Player 1"
    @ObservedObject private var themes = ThemeStore.shared
    @Environment(\.scenePhase) private var scenePhase

    @State private var guideIndex = 0
    /// Something is downloading right now (the Guide's downloads card shows). Kept apart from
    /// `Downloads` itself, whose progress ticks would redraw the whole root twice a second.
    @State private var downloadsActive = false

    private var guideRows: [GuideRow] {
        let recent = store.items
            .filter { $0.lastLaunched != nil }
            .sorted { ($0.lastLaunched ?? .distantPast) > ($1.lastLaunched ?? .distantPast) }
            .prefix(3)
        // The downloads card sits on top while something downloads; Apple Music's Now Playing card
        // under it whenever a song is loaded (playing or paused).
        var rows: [GuideRow] = downloadsActive ? [.downloads] : []
        if music.nowPlaying != nil { rows.append(.nowPlaying) }
        rows += AppSection.shown.map { GuideRow.section($0) } + [.discord, .discordApp]
        rows += recent.map { GuideRow.recent($0) }
        rows += [.add, .settings]
        return rows
    }

    /// The Guide opens on its first "Go to" row; the Now Playing and downloads cards are above it.
    private var firstGuideIndex: Int {
        guideRows.firstIndex { $0 != .nowPlaying && $0 != .downloads } ?? 0
    }

    /// The Browser hides the header and tab pills to give the page more room.
    private var chromeHidden: Bool { nav.section == .browser }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let portrait = size.height > size.width

            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    if !chromeHidden {
                        ConsoleHeader(
                            selected: nav.section,
                            profileName: profileName,
                            controllerName: controller.controllerName,
                            wide: size.width >= 900,
                            onSelect: { switchSection(to: $0) },
                            onProfile: { openGuide() }
                        )
                        .padding(.top, 4)
                        .padding(.bottom, 14)
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    Group {
                        switch nav.section {
                        case .home: HomeSummaryView()
                        case .games: LauncherSection()
                        case .store: StoreView()
                        case .watch: WatchView()
                        case .music: MusicView()
                        case .smartHome: SmartHomeView()
                        case .browser: BrowserView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                // The Browser's page runs down into the home-indicator strip (it ignores the
                // bottom safe area itself), so nothing pads it from below.
                .padding(.top, chromeHidden ? 6 : 12)
                .padding(.bottom, chromeHidden ? 0 : 12)
                .frame(width: size.width, height: size.height, alignment: .topLeading)

                // Live TV's video: in a list's corner, or full screen over everything.
                if live.isActive {
                    LivePlayerLayer(size: size, insets: geo.safeAreaInsets)
                        .zIndex(live.coversScreen ? 5 : 0)
                }

                if nav.showGuide {
                    Theme.veil.opacity(0.5)
                        .ignoresSafeArea()
                        .onTapGesture { closeGuide() }
                        .transition(.opacity)
                    GuideView(
                        rows: guideRows,
                        highlighted: guideIndex,
                        profileName: profileName,
                        onSelect: { activateGuide(at: $0) },
                        onHighlight: { index in
                            if index != guideIndex {
                                guideIndex = index
                                Haptics.tick()
                            }
                        }
                    )
                    .frame(width: portrait ? size.width * 0.84 : min(430, size.width * 0.42))
                    .padding(18)
                    .transition(.move(edge: .leading).combined(with: .opacity))
                }

                if nav.showMediaSearch {
                    MediaSearchView(startsWithControllerKeyboard: controller.controllerName != nil)
                        .frame(width: size.width, height: size.height)
                        .transition(.opacity)
                        .zIndex(2)
                }

                if let grid = nav.mediaGrid {
                    MediaGridView(request: grid)
                        .id(grid.id)
                        .frame(width: size.width, height: size.height)
                        .transition(.opacity)
                        .zIndex(2)
                }

                if nav.showMusicSearch {
                    MusicSearchView(startsWithControllerKeyboard: controller.controllerName != nil)
                        .frame(width: size.width, height: size.height)
                        .transition(.opacity)
                        .zIndex(2)
                }

                if let camera = nav.cameraViewer {
                    CameraViewerView(startID: camera)
                        .frame(width: size.width, height: size.height)
                        .transition(.opacity)
                        .zIndex(2)
                }

                if nav.showAddApps {
                    AddAppsView(startsWithControllerKeyboard: controller.controllerName != nil,
                                defaultCategory: nav.addAppsCategory,
                                console: nav.addAppsConsole)
                        .frame(width: size.width, height: size.height)
                        .transition(.opacity)
                        .zIndex(2)
                }

                // Store: search, then a grid (search's X opens its results in one), then a game
                // page over both.
                if nav.showStoreSearch {
                    StoreSearchView(startsWithControllerKeyboard: controller.controllerName != nil)
                        .frame(width: size.width, height: size.height)
                        .transition(.opacity)
                        .zIndex(2)
                }

                if let grid = nav.storeGrid {
                    StoreGridView(request: grid)
                        .id(grid.id)
                        .frame(width: size.width, height: size.height)
                        .transition(.opacity)
                        .zIndex(2)
                }

                if nav.showSteamLibrary {
                    SteamLibraryView()
                        .frame(width: size.width, height: size.height)
                        .transition(.opacity)
                        .zIndex(2.2)
                }

                if let gameID = nav.gamePage {
                    GamePageView(itemID: gameID)
                        .id(gameID)
                        .frame(width: size.width, height: size.height)
                        .transition(.opacity)
                        .zIndex(2.5)
                }

                if let route = nav.storeGame {
                    StoreGameView(route: route)
                        .id(route.id)
                        .frame(width: size.width, height: size.height)
                        .transition(.opacity)
                        .zIndex(3)
                }
            }
            .frame(width: size.width, height: size.height)
            .coordinateSpace(.named(LivePlayer.rootSpace))
            .background { HeroBackdrop(backdrop: nav.backdrop, section: nav.section) }
            .overlay(alignment: .top) {
                if let toast = nav.toast {
                    ToastView(text: toast)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            // A new theme draws everything again (state lives in NavState and the stores, so
            // where you are stays put).
            .id(themes.revision)
            .overlay(alignment: .bottom) {
                ThemeTrialBanner(clock: themes.trial, themeName: themes.active.name)
                    .padding(.bottom, 14)
            }
        }
        .onReceive(controller.events) { route($0) }
        .onReceive(SteamLibrary.shared.openRequests) { _ in
            // From Settings › Cloud or Add's Cloud tab: close those, then show the library.
            let fromSettings = nav.showSettings
            nav.showSettings = false
            nav.showAddApps = false
            DispatchQueue.main.asyncAfter(deadline: .now() + (fromSettings ? 0.45 : 0.05)) {
                withAnimation(.easeInOut(duration: 0.2)) { nav.showSteamLibrary = true }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { @MainActor in
                // At most once a day; quick to check.
                await BackupManager.shared.autoBackupIfDue(downloads: BackupDownload.current(media: media))
            }
        }
        .onReceive(InAppLinks.browserRequests) { url in
            nav.showDiscord = false
            nav.openInBrowser(url)
        }
        .onChange(of: nav.showGuide) { _, open in
            if open { guideIndex = firstGuideIndex }
        }
        .onChange(of: guideRows.map(\.id)) { old, new in
            // A card coming or going moves every row below it; keep the same row highlighted
            // (or, if the highlighted card went away, the row that took its place).
            guard nav.showGuide, old.indices.contains(guideIndex), !new.isEmpty else { return }
            if let index = new.firstIndex(of: old[guideIndex]) {
                guideIndex = index
            } else {
                guideIndex = min(guideIndex, new.count - 1)
            }
        }
        .onReceive(Downloads.shared.$items.map { $0.values.contains { $0.state == .downloading } }.removeDuplicates()) {
            downloadsActive = $0
        }
        .onChange(of: live.coversScreen) { _, full in
            // Movie mode counts Live TV full screen (and the quad box) as watching.
            if full { MovieMode.shared.started(.liveTV) } else { MovieMode.shared.stopped(.liveTV) }
        }
        .onChange(of: nav.browserRequest) { _, url in
            guard let url else { return }
            nav.browserRequest = nil
            // Out from under a movie page (or anything else on top), into a new Browser tab.
            nav.mediaRoute = nil
            nav.showGuide = false
            nav.mediaGrid = nil
            nav.showMediaSearch = false
            nav.storeGame = nil
            nav.storeGrid = nil
            nav.showStoreSearch = false
            nav.gamePage = nil
            browser.newTab(url: url)
            switchSection(to: .browser)
        }
        .modifier(AppLifecycleHooks())
        .sheet(item: $nav.editing) { item in
            EditorView(item: item, isNew: !store.contains(item.id), initialArt: store.art(for: item))
                .environmentObject(store)
        }
        .sheet(isPresented: $nav.showSettings) {
            SettingsView()
                .environmentObject(store)
                .environmentObject(controller)
                .environmentObject(media)
                .environmentObject(music)
                .environmentObject(browser)
                .environmentObject(liveTV)
        }
        .fullScreenCover(isPresented: $nav.showDiscord) {
            DiscordPanel()
                .environmentObject(discord)
        }
        .fullScreenCover(item: $nav.mediaRoute) { route in
            MediaRouteView(route: route)
                .environmentObject(media)
                .environmentObject(controller)
                .environmentObject(nav)
        }
        .task {
            // Holding B while DuoHome opens starts it on the Default theme.
            themes.watchForSafeStart {
                nav.showToast("B was held, so DuoHome started on the Default theme. Your themes are still in Settings.")
            }
        }
        .task {
            // Cloud games added before the catalog had game-ids get them (no-op otherwise).
            await CloudGear.fillMissingIDs(in: store)
        }
        .task {
            // Downloads still running from before carry on; ones that were cut off start again.
            await Downloads.shared.reconnect()
        }
        .task {
            // Your Letterboxd diary feed: now, then every few hours while DuoHome is open.
            Letterboxd.shared.media = media
            await Letterboxd.shared.keepFeedFresh()
        }
        .task {
            // Movie mode runs scenes as soon as something plays, so HomeKit starts at launch when
            // it's set up (otherwise only when Smart Home opens).
            SmartHome.shared.startForMovieModeIfNeeded()
        }
        .task {
            // A backup restored at launch says so.
            if let notice = BackupManager.shared.takeRestoreNotice() {
                try? await Task.sleep(nanoseconds: 800_000_000)
                nav.showToast(notice)
            }
            // Automatic backup (Settings › Backup): when DuoHome opens, at most once a day.
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            await BackupManager.shared.autoBackupIfDue(downloads: BackupDownload.current(media: media))
        }
        .task {
            // Your Steam library (Cloud): Steam's hours once a day, and with Keep it in sync, games
            // bought since last time are added.
            try? await Task.sleep(nanoseconds: 9_000_000_000)
            let added = await SteamLibrary.shared.dailyCheck(store: store)
            if let first = added.first {
                nav.showToast(added.count == 1 ? "Added \(first) from your Steam library to Cloud."
                              : "Added \(added.count) games from your Steam library to Cloud.")
            }
        }
        .task {
            // Store: the Wishlist's prices, once a day; a drop shows as a toast.
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            let drops = await StoreModel.shared.checkWishlistIfDue()
            if let first = drops.first {
                nav.showToast(drops.count > 1 ? "\(first), and \(drops.count - 1) more on your Wishlist" : first)
            }
        }
        .task {
            if media.isConfigured && media.needsRefresh {
                await media.scan()
            } else if media.isConfigured {
                await media.runBackgroundPasses()
            }
        }
    }

    // MARK: Controller routing

    private func route(_ button: PadButton) {
        // Apple's App Store sheet (a Store game's Get) is touch only; B closes it.
        if StoreProductSheet.shared.isShowing {
            if button == .b { StoreProductSheet.shared.dismiss() }
            return
        }

        // Trying a theme: A keeps it, B goes back. Everything else still moves around, to look.
        if themes.isTrying {
            if button == .a {
                themes.keep()
                nav.showToast("Kept \(themes.active.name)")
                return
            }
            if button == .b {
                themes.revert()
                return
            }
        }

        // Movie pages and the player handle their own input.
        if nav.mediaRoute != nil { return }

        // Full-screen live TV and the quad box take every press.
        if live.coversScreen {
            nav.liveEvents.send(button)
            return
        }

        if nav.isSheetOpen {
            if button == .b {
                Haptics.back()
                nav.editing = nil
                nav.showSettings = false
                nav.showDiscord = false
            }
            return
        }

        // A Store game page takes every press.
        if nav.gamePage != nil {
            nav.gamePageEvents.send(button)
            return
        }

        if nav.storeGame != nil {
            nav.storeGameEvents.send(button)
            return
        }

        // Search and Add take every button, Menu included (it toggles caps on the keyboard).
        if nav.isOverlayOpen {
            nav.overlayEvents.send(button)
            return
        }

        // The Browser's keyboard and menus use Menu and L2/R2 themselves.
        if nav.sectionTakesAllInput && !nav.showGuide {
            nav.sectionEvents.send(button)
            return
        }

        if nav.showGuide {
            let onNowPlaying = guideRows.indices.contains(guideIndex) && guideRows[guideIndex] == .nowPlaying
            switch button {
            case .up: moveGuide(by: -1)
            case .down: moveGuide(by: 1)
            case .a where onNowPlaying:
                Haptics.select()
                music.togglePlayPause()
            case .left where onNowPlaying, .l1 where onNowPlaying:
                Haptics.tick()
                music.previous()
            case .right where onNowPlaying, .r1 where onNowPlaying:
                Haptics.tick()
                music.next()
            case .a: activateGuide(at: guideIndex)
            case .b, .menu: closeGuide()
            default: break
            }
            return
        }

        switch button {
        // In the Browser, L2/R2 are mouse clicks; Menu (the Guide) is the way to another tab.
        case .l2 where nav.section != .browser: switchSection(by: -1)
        case .r2 where nav.section != .browser: switchSection(by: 1)
        case .menu: openGuide()
        case .options:
            Haptics.select()
            nav.showSettings = true
        default: nav.sectionEvents.send(button)
        }
    }

    private func switchSection(by delta: Int) {
        let all = AppSection.shown
        guard let i = all.firstIndex(of: nav.section) else { return }
        switchSection(to: all[(i + delta + all.count) % all.count])
    }

    private func switchSection(to section: AppSection) {
        guard section != nav.section else { return }
        withAnimation(.easeInOut(duration: 0.25)) { nav.section = section }
        Haptics.tab()
    }

    private func addTile() {
        switch nav.section {
        case .watch, .music: nav.openAddApps(category: .media)
        case .games: nav.openAddApps(for: nav.currentGamesShelf)
        case .store: nav.openAddApps(category: .game)
        case .home, .browser, .smartHome: nav.openAddApps(category: nil)
        }
    }

    // MARK: Guide

    private func openGuide() {
        nav.openGuide()
    }

    private func closeGuide(sound: Bool = true) {
        if sound { Haptics.back() }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) { nav.showGuide = false }
    }

    private func moveGuide(by delta: Int) {
        let count = guideRows.count
        guard count > 0 else { return }
        let next = min(max(guideIndex + delta, 0), count - 1)
        if next != guideIndex {
            guideIndex = next
            Haptics.tick()
        } else {
            Haptics.bump()
        }
    }

    private func activateGuide(at index: Int) {
        let rows = guideRows
        guard rows.indices.contains(index) else { return }
        let row = rows[index]
        // The Now Playing card is a control, not a destination: the Guide stays open.
        if row == .nowPlaying {
            Haptics.select()
            music.togglePlayPause()
            return
        }
        closeGuide(sound: false)
        switch row {
        case .nowPlaying:
            break
        case .downloads:
            // The first download's page, where X pauses or carries on.
            Haptics.select()
            if let group = Downloads.shared.activeGroups.first {
                nav.mediaRoute = MediaRoute(titleID: group.titleID, autoplay: nil)
            }
        case .section(let section):
            switchSection(to: section)
        case .discord:
            Haptics.select()
            nav.showDiscord = true
        case .discordApp:
            if let url = URL(string: "discord://") {
                UIApplication.shared.open(url) { opened in
                    if !opened {
                        Task { @MainActor in nav.showToast("The Discord app isn't installed.") }
                    }
                }
            }
        case .recent(let item):
            Haptics.launch()
            Task { @MainActor in
                if await AppLauncher.launch(item) {
                    store.markLaunched(item.id)
                } else {
                    nav.showToast("Couldn't open \(item.name).")
                }
            }
        case .add:
            addTile()
        case .settings:
            Haptics.select()
            nav.showSettings = true
        }
    }
}

/// A movie or show page, with the player layered on top when something's playing. Movies opened
/// from a page's collection row stack on top of it; B goes back down the stack.
struct MediaRouteView: View {
    let route: MediaRoute
    @EnvironmentObject private var media: MediaLibrary
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput
    @State private var playback: PlaybackRequest?
    @State private var started = false
    /// Titles opened from collection rows, on top of the route's own title.
    @State private var stack: [String] = []
    /// Where focus was on each page under the top one, so B lands back on the same poster.
    @State private var savedFocus: [String: DetailFocus] = [:]
    /// The root's toast sits under this full-screen cover, so pages show their own.
    @State private var message: String?
    @State private var messageTask: Task<Void, Never>?

    private var currentID: String { stack.last ?? route.titleID }

    /// The right stick scrolls the page while it's showing (not under the player).
    private var wantsRightStick: Bool { playback == nil && controller.controllerName != nil }

    var body: some View {
        ZStack {
            if let title = media.title(withID: currentID) {
                MediaDetailView(
                    title: title,
                    isActive: playback == nil,
                    initialFocus: savedFocus[currentID],
                    onPlay: { request in playback = request },
                    onOpenTitle: { id, focus in open(id, from: focus) },
                    onMessage: { show($0) },
                    onClose: { back() }
                )
                .id(currentID)
                .transition(.opacity)
            } else {
                Theme.background.ignoresSafeArea()
                Button("Close") { back() }
                    .buttonStyle(.glass)
            }
            if let request = playback {
                // Video is always dark, whatever the theme.
                PlayerView(request: request, onClose: { closePlayer() })
                    .environment(\.colorScheme, .dark)
                    .id(request.id)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .overlay(alignment: .top) {
            if let message, playback == nil {
                ToastView(text: message)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onAppear {
            if !started, let auto = route.autoplay {
                started = true
                playback = auto
            }
        }
        .onChange(of: wantsRightStick, initial: true) { _, on in
            controller.setRightStickStream(on)
        }
        .onDisappear {
            controller.setRightStickStream(false)
            messageTask?.cancel()
        }
    }

    private func open(_ id: String, from focus: DetailFocus) {
        guard id != currentID else { return }
        savedFocus[currentID] = focus
        withAnimation(.easeInOut(duration: 0.2)) { stack.append(id) }
    }

    private func back() {
        if stack.isEmpty {
            nav.mediaRoute = nil
        } else {
            withAnimation(.easeInOut(duration: 0.2)) { _ = stack.removeLast() }
        }
    }

    private func show(_ text: String) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { message = text }
        messageTask?.cancel()
        messageTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { message = nil }
        }
    }

    private func closePlayer() {
        // Continue Watching opens straight into the player; closing it closes the page too.
        if route.autoplay != nil && stack.isEmpty {
            nav.mediaRoute = nil
        } else {
            withAnimation(.easeOut(duration: 0.2)) { playback = nil }
        }
    }
}

/// App-wide hooks: applies the theme, and tells UI sounds and background music what the app is
/// doing (in the foreground or not, Apple Music playing or not).
private struct AppLifecycleHooks: ViewModifier {
    @EnvironmentObject private var music: MusicController
    @EnvironmentObject private var live: LivePlayer
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppearanceMode.storageKey) private var appearanceRaw = AppearanceMode.dark.rawValue

    func body(content: Content) -> some View {
        content
            .onAppear {
                applyAppearance()
                // The window may only just be attached; apply once more on the next pass.
                DispatchQueue.main.async { applyAppearance() }
                UISounds.shared.prepare()
                BackgroundMusic.shared.start()
                // A game was running when iOS closed DuoHome: its play time ends now.
                PlayTime.shared.appBecameActive()
            }
            .onChange(of: appearanceRaw) { _, _ in applyAppearance() }
            .onChange(of: scenePhase) { _, phase in
                BackgroundMusic.shared.setAppActive(phase == .active)
                if phase == .active { applyAppearance() }
                // Live TV lets go of its stream in the background and picks the channel up again.
                if phase == .background { live.suspend() }
                if phase == .active { live.resume() }
                // Play time: a session runs from opening a game until you're back in DuoHome.
                if phase == .background { PlayTime.shared.appWentAway() }
                if phase == .active { PlayTime.shared.appBecameActive() }
            }
            .onChange(of: music.isPlaying) { _, _ in
                // Apple Music started or stopped: look at iOS's "other audio" signal right away.
                BackgroundMusic.shared.recheckOtherAudio()
            }
    }

    private func applyAppearance() {
        AppearanceApplier.apply(AppearanceMode(stored: appearanceRaw))
    }
}
