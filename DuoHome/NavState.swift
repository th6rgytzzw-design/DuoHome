import Combine
import SwiftUI

/// Opens a movie or show page, optionally starting playback right away (Continue Watching).
struct MediaRoute: Identifiable, Equatable {
    let id = UUID()
    let titleID: String
    var autoplay: PlaybackRequest?

    static func == (lhs: MediaRoute, rhs: MediaRoute) -> Bool { lhs.id == rhs.id }
}

struct PlaybackRequest: Identifiable, Equatable {
    let id = UUID()
    let file: MediaFile
    let heading: String
    let subheading: String?
    let startAt: Double

    static func == (lhs: PlaybackRequest, rhs: PlaybackRequest) -> Bool { lhs.id == rhs.id }
}

/// A full-screen poster grid in Watch: All Movies, All Shows, or every title in one row (Show all).
struct MediaGridRequest: Identifiable, Equatable {
    enum Source: Equatable {
        case allMovies
        case allShows
        /// A row from the main page, by its ID.
        case row(String)
    }

    let id = UUID()
    let source: Source
    let title: String
    /// The row's titles in the row's order (empty for All Movies and All Shows, which read the
    /// library directly).
    var items: [MediaRowItem] = []

    static func == (lhs: MediaGridRequest, rhs: MediaGridRequest) -> Bool { lhs.id == rhs.id }
}

/// App-wide navigation: which section is showing, what's presented on top, and the shared backdrop.
final class NavState: ObservableObject {
    @Published var section: AppSection = .home {
        didSet { if section != oldValue { previousSection = oldValue } }
    }
    /// The tab you came from, so leaving the Browser with B goes back there.
    private(set) var previousSection: AppSection = .home
    /// The section wants every press, Menu and L2/R2 included (the Browser while its keyboard or
    /// one of its menus is open).
    @Published var sectionTakesAllInput = false
    @Published var editing: LauncherItem?
    @Published var showSettings = false
    @Published var showDiscord = false
    @Published var showGuide = false
    @Published var mediaRoute: MediaRoute?
    /// Watch search, shown full screen over everything.
    @Published var showMediaSearch = false
    /// Apple Music search, full screen.
    @Published var showMusicSearch = false
    /// Watch's full-screen poster grid (All Movies, All Shows, Show all).
    @Published var mediaGrid: MediaGridRequest?
    /// The Add screen (App Store, installed apps, RewindBox games), full screen.
    @Published var showAddApps = false
    /// The shelf the Add screen files new tiles under by default.
    var addAppsCategory: ItemCategory?
    /// Opened from a console shelf: Add starts on RewindBox game, showing just that console.
    var addAppsConsole: GameConsole?
    /// A Games shelf to show next time Games appears (Home's X on a cloud game asks for Cloud).
    @Published var gamesShelfRequest: Shelf?
    /// The shelf Games is showing, so + adds to it.
    var currentGamesShelf: Shelf = .all
    @Published var toast: String?
    @Published var backdrop = Backdrop.empty
    /// A camera shown live and full screen (Smart Home), by its accessory's ID.
    @Published var cameraViewer: UUID?
    /// A link to open in a new Browser tab, from anywhere (a movie page's Open on Letterboxd).
    /// The root closes what's on top, switches to the Browser and opens it.
    @Published var browserRequest: URL?
    /// Store (Phase 13): Show all, search results or the Wishlist, as a full-screen grid.
    @Published var storeGrid: StoreGridRequest?
    /// Store search, full screen.
    @Published var showStoreSearch = false
    /// A Store game page, on top of everything else.
    @Published var storeGame: StoreGameRoute?
    /// A library game's page (Phase 15), by tile ID.
    @Published var gamePage: UUID?
    /// Your Steam library, to add to Cloud (Phase 16b), full screen.
    @Published var showSteamLibrary = false

    /// Controller presses meant for the visible section (the root keeps L2/R2, Menu and View).
    let sectionEvents = PassthroughSubject<PadButton, Never>()
    /// Every controller press while a full-screen overlay (like search) is open, Menu included.
    let overlayEvents = PassthroughSubject<PadButton, Never>()
    /// Every controller press while live TV is full screen.
    let liveEvents = PassthroughSubject<PadButton, Never>()
    /// Every controller press while a Store game page is open.
    let storeGameEvents = PassthroughSubject<PadButton, Never>()
    /// Every controller press while a library game's page is open.
    let gamePageEvents = PassthroughSubject<PadButton, Never>()

    private var toastTask: Task<Void, Never>?

    var isSheetOpen: Bool { editing != nil || showSettings || showDiscord }

    /// A full-screen layer that takes every controller press.
    var isOverlayOpen: Bool {
        showMediaSearch || showMusicSearch || showAddApps || mediaGrid != nil || cameraViewer != nil
            || showStoreSearch || storeGrid != nil || showSteamLibrary
    }

    /// A library game's page.
    func openGamePage(_ id: UUID) {
        Haptics.select()
        withAnimation(.easeInOut(duration: 0.2)) { gamePage = id }
    }

    /// A Store game's page.
    func openStoreGame(_ game: StoreGame) {
        Haptics.select()
        withAnimation(.easeInOut(duration: 0.2)) { storeGame = StoreGameRoute(game: game) }
    }

    /// Opens the Guide (Menu). The root picks which row starts highlighted.
    func openGuide() {
        guard !showGuide else { return }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { showGuide = true }
        Haptics.select()
    }

    func openAddApps(category: ItemCategory?, console: GameConsole? = nil) {
        addAppsCategory = category
        addAppsConsole = console
        Haptics.select()
        withAnimation(.easeInOut(duration: 0.2)) { showAddApps = true }
    }

    /// Add, aimed at a Games shelf: Cloud games, a console's emulator games, or apps.
    func openAddApps(for shelf: Shelf) {
        switch shelf {
        case .cloud: openAddApps(category: .cloud)
        case .console(let console): openAddApps(category: .game, console: console)
        case .category(let category): openAddApps(category: category)
        case .all, .native: openAddApps(category: nil)
        }
    }

    func openInBrowser(_ url: URL) {
        browserRequest = url
    }

    func showToast(_ text: String) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { toast = text }
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { self?.toast = nil }
        }
    }
}
