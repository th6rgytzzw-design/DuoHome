import SwiftUI

/// Store › Search (or R3): App Store games (Apple's search, games only, up to 200) or Steam games
/// on GeForce NOW (NVIDIA's list, by name, as you type).
///
/// Every match shows, with its marks; X opens the results in a grid with the same sort and
/// filters as Show all. Controller on the results: d-pad moves, A opens the game's page, Y adds
/// to or removes from the Wishlist, X sort and filter, ↑ from the top row (or ≡) the keyboard,
/// L2/R2 (or L1/R1) switch stores, B closes.
struct StoreSearchView: View {
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput
    @ObservedObject private var model = StoreModel.shared

    @StateObject private var keyboard = KeyboardModel(submitLabel: "Search")
    @State private var keyboardOpen: Bool
    @State private var systemEditing: Bool
    @State private var tab: StoreKind
    @State private var focus = 0
    @State private var gridColumns = 4
    @State private var appResults: [String] = []
    @State private var searchedTerm = ""
    @State private var searching = false
    @State private var failed = false
    @State private var searchTask: Task<Void, Never>?

    init(startsWithControllerKeyboard: Bool) {
        _keyboardOpen = State(initialValue: startsWithControllerKeyboard)
        _systemEditing = State(initialValue: !startsWithControllerKeyboard)
        let saved = UserDefaults.standard.string(forKey: "store.kind") ?? StoreKind.appStore.rawValue
        _tab = State(initialValue: StoreKind(rawValue: saved) ?? .appStore)
    }

    private var query: String { keyboard.text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var keyboardVisible: Bool { keyboardOpen && !systemEditing }
    private var controllerOnResults: Bool { !keyboardVisible && !systemEditing && controller.controllerName != nil }

    private var results: [StoreGame] {
        switch tab {
        case .appStore: return appResults.compactMap { model.game($0) }
        case .steam: return model.searchSteam(query)
        }
    }

    var body: some View {
        let list = results
        SearchScreen(
            keyboard: keyboard,
            placeholder: tab == .appStore ? "App Store game" : "Steam game on GeForce NOW",
            tabs: StoreKind.allCases.map(\.title),
            selectedTab: StoreKind.allCases.firstIndex(of: tab) ?? 0,
            heading: heading(count: list.count),
            note: note,
            resultCount: list.count,
            focus: controllerOnResults ? focus : nil,
            keyboardVisible: keyboardVisible,
            systemEditing: $systemEditing,
            gridColumns: $gridColumns,
            cardTargetWidth: tab == .appStore ? 140 : 150,
            controllerConnected: controller.controllerName != nil,
            resultHints: [("A", "Details"), ("Y", "Wishlist"), ("X", "Sort and filter"), ("≡", "Keyboard"), ("L2", "Stores"), ("B", "Close")],
            extraButton: (symbol: "line.3.horizontal.decrease.circle", action: { openGrid() }),
            onSelectTab: { select(StoreKind.allCases[$0]) },
            onToggleKeyboard: { if keyboardVisible { closeKeyboard() } else { openKeyboard() } },
            onSubmit: { showResults() },
            onClose: { close() },
            onTapResult: { index in
                if index == focus, list.indices.contains(index) {
                    nav.openStoreGame(list[index])
                } else {
                    focus = index
                    Haptics.tick()
                }
            },
            card: { index, width, focused in
                if list.indices.contains(index) {
                    StoreGameCard(game: list[index], width: width, aspect: tab == .appStore ? 1 : 1.5, focused: focused,
                                  wishlisted: model.isWishlisted(list[index].id))
                }
            }
        )
        .onReceive(nav.overlayEvents) { handle($0) }
        .onChange(of: keyboard.text) { _, _ in
            focus = 0
            if tab == .appStore { scheduleSearch() }
        }
        .task { if tab == .steam { await model.load(.steam) } }
    }

    private func heading(count: Int) -> String {
        if query.isEmpty { return tab == .appStore ? "Search App Store games" : "Search Steam games on GeForce NOW" }
        switch tab {
        case .appStore:
            if searching && count == 0 { return "Searching…" }
            if failed { return "Couldn't reach the App Store" }
            return count == 0 ? "No games found for “\(query)”" : (count == 1 ? "1 game" : "\(count) games")
        case .steam:
            if case .loading(let message) = model.steamState, count == 0 { return message }
            return count == 0 ? "Not on GeForce NOW (Steam)" : (count == 1 ? "1 game" : "\(count) games")
        }
    }

    private var note: String? {
        guard query.isEmpty else { return nil }
        switch tab {
        case .appStore:
            return "Every match shows here, with a controller mark once it's checked. X (or the filter button) opens them in a grid with the same filters as Show all."
        case .steam:
            return "Only Steam games on GeForce NOW. Matches show as you type."
        }
    }

    // MARK: Searching

    private func scheduleSearch() {
        searchTask?.cancel()
        let term = query
        guard !term.isEmpty else {
            appResults = []
            searching = false
            failed = false
            return
        }
        searching = true
        searchTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            let found = await model.searchAppStore(term)
            guard !Task.isCancelled else { return }
            failed = found == nil
            appResults = (found ?? []).map(\.id)
            searchedTerm = term
            searching = false
            focus = 0
            // Marks for what's showing.
            model.prepare(gridIDs: Array(appResults.prefix(40)), checks: true)
        }
    }

    private func select(_ store: StoreKind) {
        guard store != tab else { return }
        tab = store
        focus = 0
        Haptics.tab()
        if store == .appStore {
            scheduleSearch()
        } else {
            Task { await model.load(.steam) }
        }
    }

    private func switchTab(by delta: Int) {
        let all = StoreKind.allCases
        let index = all.firstIndex(of: tab) ?? 0
        select(all[(index + delta + all.count) % all.count])
    }

    /// The results as a grid, with sort and filters.
    private func openGrid() {
        let list = results
        guard !list.isEmpty else {
            Haptics.bump()
            return
        }
        Haptics.select()
        withAnimation(.easeInOut(duration: 0.2)) {
            nav.storeGrid = StoreGridRequest(source: .search(query), title: "“\(query)”", kind: tab,
                                             gameIDs: list.map(\.id), orderName: "Best match")
        }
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
        withAnimation(.easeInOut(duration: 0.2)) { nav.showStoreSearch = false }
    }

    // MARK: Controller

    private func handle(_ button: PadButton) {
        // A grid opened from here is on top and takes the controller.
        guard nav.storeGrid == nil else { return }
        if systemEditing {
            if button == .b || button == .y { systemEditing = false }
            return
        }
        switch button {
        case .l2: switchTab(by: -1); return
        case .r2: switchTab(by: 1); return
        default: break
        }

        if keyboardVisible {
            switch keyboard.handle(button) {
            case .submit: showResults()
            case .close: closeKeyboard()
            default: break
            }
            return
        }

        let list = results
        guard !list.isEmpty else {
            switch button {
            case .b: close()
            case .x, .y, .up, .a, .menu: openKeyboard()
            case .l1: switchTab(by: -1)
            case .r1: switchTab(by: 1)
            default: break
            }
            return
        }

        switch button {
        case .left, .right, .up, .down:
            switch GridFocus.move(focus, by: button, count: list.count, columns: gridColumns) {
            case .moved(let next):
                focus = next
                Haptics.tick()
            case .edge:
                Haptics.bump()
            case .leaveTop:
                openKeyboard()
            }
        case .l1: switchTab(by: -1)
        case .r1: switchTab(by: 1)
        case .a:
            if list.indices.contains(focus) { nav.openStoreGame(list[focus]) }
        case .y:
            if list.indices.contains(focus) {
                let game = list[focus]
                let added = model.toggleWishlist(game)
                Haptics.select()
                nav.showToast(added ? "Added \(game.name) to your Wishlist." : "Removed \(game.name) from your Wishlist.")
            }
        case .x: openGrid()
        case .menu: openKeyboard()
        case .b: close()
        default: break
        }
    }
}
