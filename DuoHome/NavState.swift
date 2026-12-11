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
    /// The Add screen (App Store, installed apps, RewindBox games), full screen.
    @Published var showAddApps = false
    /// The shelf the Add screen files new tiles under by default.
    var addAppsCategory: ItemCategory?
    @Published var toast: String?
    @Published var backdrop = Backdrop.empty

    /// Controller presses meant for the visible section (the root keeps L2/R2, Menu and View).
    let sectionEvents = PassthroughSubject<PadButton, Never>()
    /// Every controller press while a full-screen overlay (like search) is open, Menu included.
    let overlayEvents = PassthroughSubject<PadButton, Never>()

    private var toastTask: Task<Void, Never>?

    var isSheetOpen: Bool { editing != nil || showSettings || showDiscord }

    /// A full-screen layer that takes every controller press.
    var isOverlayOpen: Bool { showMediaSearch || showMusicSearch || showAddApps }

    /// Opens the Guide (Menu). The root picks which row starts highlighted.
    func openGuide() {
        guard !showGuide else { return }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { showGuide = true }
        Haptics.select()
    }

    func openAddApps(category: ItemCategory?) {
        addAppsCategory = category
        Haptics.select()
        withAnimation(.easeInOut(duration: 0.2)) { showAddApps = true }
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
