import MediaPlayer
import SwiftUI

/// Full-screen Apple Music search, opened from the Music tab (Search button or right-stick click).
/// Two tabs: Apple Music's catalog and your own library. Results play through the Music app.
///
/// Controller on the results: d-pad moves, A plays, Y pauses, X or ↑ from the top row goes back
/// to the keyboard, L2/R2 (or L1/R1) switch tabs, B closes.
struct MusicSearchView: View {
    enum Tab: Int, CaseIterable {
        case catalog, library

        var title: String {
            switch self {
            case .catalog: return "Apple Music"
            case .library: return "Your library"
            }
        }
    }

    @EnvironmentObject private var music: MusicController
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput

    @StateObject private var keyboard = KeyboardModel(submitLabel: "Search")
    @State private var keyboardOpen: Bool
    @State private var systemEditing: Bool
    @State private var tab: Tab = .catalog
    @State private var focus = 0
    @State private var gridColumns = 4
    @State private var catalogResults: [MusicResult] = []
    @State private var libraryResults: [MusicResult] = []
    @State private var searching = false
    @State private var searchTask: Task<Void, Never>?

    init(startsWithControllerKeyboard: Bool) {
        _keyboardOpen = State(initialValue: startsWithControllerKeyboard)
        _systemEditing = State(initialValue: !startsWithControllerKeyboard)
    }

    private var query: String { keyboard.text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var keyboardVisible: Bool { keyboardOpen && !systemEditing }
    private var controllerOnResults: Bool { !keyboardVisible && !systemEditing && controller.controllerName != nil }
    private var results: [MusicResult] { tab == .catalog ? catalogResults : libraryResults }

    var body: some View {
        SearchScreen(
            keyboard: keyboard,
            placeholder: "Songs, albums, artists",
            tabs: Tab.allCases.map(\.title),
            selectedTab: tab.rawValue,
            heading: heading,
            note: note,
            resultCount: results.count,
            focus: controllerOnResults ? focus : nil,
            keyboardVisible: keyboardVisible,
            systemEditing: $systemEditing,
            gridColumns: $gridColumns,
            cardTargetWidth: 118,
            controllerConnected: controller.controllerName != nil,
            resultHints: [("A", "Play"), ("Y", "Pause"), ("X", "Keyboard"), ("L2", "Tabs"), ("B", "Close")],
            onSelectTab: { select(Tab(rawValue: $0) ?? .catalog) },
            onToggleKeyboard: { if keyboardVisible { closeKeyboard() } else { openKeyboard() } },
            onSubmit: { showResults() },
            onClose: { close() },
            onTapResult: { index in
                focus = index
                play(at: index)
            },
            card: { index, width, focused in card(index, width: width, focused: focused) }
        )
        .onReceive(nav.overlayEvents) { handle($0) }
        .onChange(of: keyboard.text) { _, _ in
            focus = 0
            scheduleSearch()
        }
    }

    // MARK: Text

    private var heading: String {
        if query.isEmpty { return tab == .catalog ? "Search Apple Music" : "Search your library" }
        if searching && results.isEmpty { return "Searching…" }
        return results.isEmpty ? "No matches for “\(query)”" : "\(results.count) results"
    }

    private var note: String? {
        if !music.isAuthorized {
            return "Allow access to Apple Music in the Music tab first, so DuoHome can play through the Music app."
        }
        if query.isEmpty {
            return tab == .catalog
                ? "Playing songs from the catalog needs an Apple Music subscription. Albums play in order; artists play their best-known songs."
                : "Your playlists, albums, artists and songs."
        }
        return nil
    }

    // MARK: Cards

    @ViewBuilder
    private func card(_ index: Int, width: CGFloat, focused: Bool) -> some View {
        let list = results
        if list.indices.contains(index) {
            let result = list[index]
            SearchResultTile(
                title: result.title,
                subtitle: result.subtitle,
                width: width,
                focused: focused,
                cornerRadius: result.kind == .artist ? 0.5 : 0.1
            ) {
                if let image = result.artwork {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if let url = result.artworkURL {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            placeholder(result.kind, width: width)
                        }
                    }
                } else {
                    placeholder(result.kind, width: width)
                }
            }
        }
    }

    private func placeholder(_ kind: MusicResult.Kind, width: CGFloat) -> some View {
        let symbol: String
        switch kind {
        case .song: symbol = "music.note"
        case .album: symbol = "square.stack"
        case .artist: symbol = "music.mic"
        case .playlist: symbol = "music.note.list"
        }
        return Image(systemName: symbol)
            .font(.system(size: width * 0.28, weight: .regular))
            .foregroundStyle(Theme.text.opacity(0.45))
    }

    // MARK: Searching

    private func scheduleSearch() {
        searchTask?.cancel()
        let term = query
        guard !term.isEmpty else {
            catalogResults = []
            libraryResults = []
            searching = false
            return
        }
        searching = true
        searchTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            libraryResults = MusicSearch.library(term)
            let found = await MusicSearch.catalog(term)
            guard !Task.isCancelled else { return }
            catalogResults = found
            searching = false
        }
    }

    // MARK: Playing

    private func play(at index: Int) {
        let list = results
        guard list.indices.contains(index) else { return }
        let result = list[index]
        guard music.isAuthorized else {
            music.requestAccess()
            return
        }
        Haptics.select()
        nav.showToast("Playing \(result.title)")
        switch result.playable {
        case .librarySong(let song):
            music.play(collection: MPMediaItemCollection(items: [song]))
        case .libraryCollection(let collection):
            music.play(collection: collection)
        case .catalogSong(let id):
            music.play(storeIDs: [id])
        case .catalogAlbum(let id):
            Task { @MainActor in
                let ids = await MusicSearch.albumTrackIDs(id)
                if ids.isEmpty { nav.showToast("Couldn't load that album.") } else { music.play(storeIDs: ids) }
            }
        case .catalogArtist(let id):
            Task { @MainActor in
                let ids = await MusicSearch.artistTrackIDs(id)
                if ids.isEmpty { nav.showToast("Couldn't load that artist's songs.") } else { music.play(storeIDs: ids) }
            }
        }
    }

    // MARK: Navigation

    private func select(_ newTab: Tab) {
        guard newTab != tab else { return }
        tab = newTab
        focus = 0
        Haptics.tab()
    }

    private func switchTab(by delta: Int) {
        let all = Tab.allCases
        select(all[(tab.rawValue + delta + all.count) % all.count])
    }

    private func showResults() {
        guard !results.isEmpty else {
            Haptics.bump()
            return
        }
        focus = 0
        withAnimation(.easeInOut(duration: 0.2)) { keyboardOpen = false }
        Haptics.tick()
    }

    private func openKeyboard() {
        systemEditing = false
        withAnimation(.easeInOut(duration: 0.2)) { keyboardOpen = true }
        Haptics.tick()
    }

    private func closeKeyboard() {
        withAnimation(.easeInOut(duration: 0.2)) { keyboardOpen = false }
        focus = 0
    }

    private func close() {
        systemEditing = false
        searchTask?.cancel()
        Haptics.back()
        withAnimation(.easeInOut(duration: 0.2)) { nav.showMusicSearch = false }
    }

    // MARK: Controller

    private func handle(_ button: PadButton) {
        if systemEditing {
            if button == .b || button == .y { systemEditing = false }
            return
        }
        if button == .l2 || button == .r2 {
            switchTab(by: button == .l2 ? -1 : 1)
            return
        }
        if keyboardVisible {
            switch keyboard.handle(button) {
            case .submit: showResults()
            case .close: closeKeyboard()
            default: break
            }
            return
        }
        guard !results.isEmpty else {
            switch button {
            case .b: close()
            case .x, .up, .a, .r3: openKeyboard()
            case .y: music.togglePlayPause()
            case .l1: switchTab(by: -1)
            case .r1: switchTab(by: 1)
            default: break
            }
            return
        }
        switch button {
        case .left, .right, .up, .down:
            switch GridFocus.move(focus, by: button, count: results.count, columns: gridColumns) {
            case .moved(let next):
                focus = next
                Haptics.tick()
            case .edge:
                Haptics.bump()
            case .leaveTop:
                openKeyboard()
            }
        case .a: play(at: focus)
        case .y: music.togglePlayPause()
        case .x, .r3: openKeyboard()
        case .l1: switchTab(by: -1)
        case .r1: switchTab(by: 1)
        case .b: close()
        default: break
        }
    }
}
