import SwiftUI
import UIKit

/// The Add screen (Y in Games, +, or the Guide). Four tabs:
/// - App Store: search the store; apps are added with their real icon and bundle ID, so they
///   open instantly with no shortcut.
/// - Installed: the apps on this iPhone, sideloaded ones included (nx2apple games, Kodi…).
/// - Emulator game: a game for ARMSX2, MeloNX, Dolphin or RewindBox, set to its console (or a
///   pasted launch link, like ARMSX2's Copy Launch Link).
/// - Cloud: GeForce NOW games from NVIDIA's list (or any name), played through CloudGear.
/// Opened from a Games shelf, it starts on that shelf's tab (Cloud, or Emulator game for a
/// console, showing just that console).
///
/// Controller on the results: d-pad moves, A adds, Y changes the shelf it goes on, X or ↑ from
/// the top row goes to the keyboard, L2/R2 (or L1/R1) switch tabs, View adds a tile by hand,
/// B closes.
struct AddAppsView: View {
    enum Tab: Int, CaseIterable {
        case appStore, installed, emulator, cloud

        var title: String {
            switch self {
            case .appStore: return "App Store"
            case .installed: return "Installed"
            case .emulator: return "Emulator game"
            case .cloud: return "Cloud"
            }
        }
    }

    /// A result on the Cloud tab: a game from NVIDIA's list, or the name as typed.
    private enum CloudResult {
        case game(GFNGame)
        case typed(String)

        var name: String {
            switch self {
            case .game(let game): return game.title
            case .typed(let name): return name
            }
        }
    }

    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput
    @ObservedObject private var catalog = GFNCatalog.shared

    let defaultCategory: ItemCategory?
    /// Opened from a console shelf: just that console's emulator options, and installed apps
    /// added here (nx2apple games) are set to it.
    let console: GameConsole?

    @StateObject private var keyboard = KeyboardModel(submitLabel: "Search")
    @State private var keyboardOpen: Bool
    @State private var systemEditing: Bool
    @State private var tab: Tab
    @State private var focus = 0
    @State private var gridColumns = 4
    @State private var storeResults: [StoreApp] = []
    @State private var searching = false
    @State private var searchTask: Task<Void, Never>?
    @State private var installed: [InstalledApp]?
    @State private var installedLoaded = false
    @State private var icons: [String: UIImage] = [:]
    /// Shelf choices made with Y, by result key.
    @State private var shelfChoice: [String: ItemCategory] = [:]
    @State private var adding: Set<String> = []
    /// GeForce NOW matches for the current text, worked out once per change.
    @State private var cloudMatches: [GFNGame] = []

    init(startsWithControllerKeyboard: Bool, defaultCategory: ItemCategory?, console: GameConsole? = nil) {
        self.defaultCategory = defaultCategory
        self.console = console
        _keyboardOpen = State(initialValue: startsWithControllerKeyboard)
        _systemEditing = State(initialValue: !startsWithControllerKeyboard)
        // Opened from the Cloud shelf it starts on Cloud, from a console shelf on Emulator game.
        let start: Tab = defaultCategory == .cloud ? .cloud : (console != nil ? .emulator : .appStore)
        _tab = State(initialValue: start)
    }

    /// One card on Emulator game: an emulator for a console.
    private struct EmulatorOption: Hashable {
        let emulator: Emulator
        let console: GameConsole
    }

    /// Emulator game's cards after "Paste a launch link": the shelf's console only, or every
    /// console (Switch, PS2, Wii, GameCube first).
    private var emulatorOptions: [EmulatorOption] {
        let consoles: [GameConsole]
        if let console {
            consoles = [console]
        } else {
            let main: [GameConsole] = [.nintendoSwitch, .ps2, .wii, .gc]
            consoles = main + GameConsole.rewindBox.filter { !main.contains($0) }
        }
        return consoles.flatMap { console in
            Emulator.emulators(for: console).map { EmulatorOption(emulator: $0, console: console) }
        }
    }

    /// The shelf App Store and installed apps default to. Cloud isn't one of those shelves.
    private var appShelfDefault: ItemCategory? { defaultCategory == .cloud ? nil : defaultCategory }

    private var cloudResults: [CloudResult] {
        guard !query.isEmpty else { return [] }
        var results = cloudMatches.map { CloudResult.game($0) }
        let typedKey = GFNCatalog.fold(query)
        if !typedKey.isEmpty && !cloudMatches.contains(where: { $0.key == typedKey }) {
            results.append(.typed(query))
        }
        return results
    }

    private var query: String { keyboard.text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var keyboardVisible: Bool { keyboardOpen && !systemEditing }
    private var controllerOnResults: Bool { !keyboardVisible && !systemEditing && controller.controllerName != nil }

    private var installedMatches: [InstalledApp] {
        let all = installed ?? []
        guard !query.isEmpty else { return all }
        return all.filter {
            $0.name.localizedCaseInsensitiveContains(query) || $0.bundleID.localizedCaseInsensitiveContains(query)
        }
    }

    private var resultCount: Int {
        switch tab {
        case .appStore: return storeResults.count
        case .installed: return installedMatches.count
        case .emulator: return 1 + emulatorOptions.count
        case .cloud: return cloudResults.count
        }
    }

    var body: some View {
        SearchScreen(
            keyboard: keyboard,
            placeholder: placeholder,
            tabs: Tab.allCases.map(\.title),
            selectedTab: tab.rawValue,
            heading: heading,
            note: note,
            resultCount: resultCount,
            focus: controllerOnResults ? focus : nil,
            keyboardVisible: keyboardVisible,
            systemEditing: $systemEditing,
            gridColumns: $gridColumns,
            cardTargetWidth: 112,
            controllerConnected: controller.controllerName != nil,
            resultHints: resultHints,
            extraButton: (symbol: "square.and.pencil", action: { addManually() }),
            onSelectTab: { select(Tab(rawValue: $0) ?? .appStore) },
            onToggleKeyboard: { if keyboardVisible { closeKeyboard() } else { openKeyboard() } },
            onSubmit: { showResults() },
            onClose: { close() },
            onTapResult: { index in
                focus = index
                add(at: index)
            },
            card: { index, width, focused in card(index, width: width, focused: focused) }
        )
        .onReceive(nav.overlayEvents) { handle($0) }
        .onChange(of: keyboard.text) { _, _ in
            focus = 0
            if tab == .appStore { scheduleSearch() }
            updateCloudMatches()
        }
        .onChange(of: catalog.state) { _, _ in updateCloudMatches() }
        .task {
            if tab == .cloud { await catalog.load() }
        }
    }

    private var placeholder: String {
        switch tab {
        case .emulator: return console == .ps2 ? "Game name or file name (for ARMSX2)" : "Game name"
        case .cloud: return "GeForce NOW game"
        case .appStore, .installed: return "App name"
        }
    }

    private func updateCloudMatches() {
        cloudMatches = query.isEmpty ? [] : catalog.search(query)
    }

    // MARK: Text

    private var heading: String {
        switch tab {
        case .appStore:
            if query.isEmpty { return "Search the App Store" }
            if searching && storeResults.isEmpty { return "Searching…" }
            return storeResults.isEmpty ? "No apps found for “\(query)”" : "\(storeResults.count) apps"
        case .installed:
            guard let installed else { return "Installed apps" }
            if installed.isEmpty { return "No apps found" }
            return query.isEmpty ? "\(installed.count) apps on this iPhone" : "\(installedMatches.count) matches"
        case .emulator:
            return query.isEmpty ? "Type the game's name, or paste its launch link" : "Add “\(query)” for…"
        case .cloud:
            if query.isEmpty { return "Search GeForce NOW games" }
            if catalog.state == .loading && cloudMatches.isEmpty { return "Loading GeForce NOW's games…" }
            return cloudMatches.isEmpty ? "Not in GeForce NOW's list" : "\(cloudMatches.count) GeForce NOW games"
        }
    }

    private var note: String? {
        switch tab {
        case .appStore:
            return query.isEmpty ? "Apps you add open instantly by bundle ID, with their real icon. Games also get box art from SteamGridDB." : nil
        case .installed:
            if installedLoaded && (installed ?? []).isEmpty {
                return "iOS didn't let DuoHome list your apps. Search the App Store instead, or add a tile by hand with its bundle ID."
            }
            return "Apps that aren't from the App Store (like nx2apple Switch games) go to Games. Press Y or hold to pick another shelf."
        case .emulator:
            return emulatorNote
        case .cloud:
            if catalog.state == .failed {
                return "Couldn't load GeForce NOW's game list. You can still add any name: type it and press A."
            }
            return query.isEmpty
                ? "Cloud games go to the Cloud tab and open in CloudGear, with box art from SteamGridDB. To start one straight away, paste its GeForce NOW link (Cloud › X). Not in the list? Type its name and add it anyway."
                : nil
        }
    }

    private var resultHints: [(glyph: String, text: String)] {
        switch tab {
        case .emulator, .cloud:
            return [("A", "Add"), ("X", "Keyboard"), ("L2", "Tabs"), ("B", "Close")]
        default:
            return [("A", "Add"), ("Y", "Shelf"), ("X", "Keyboard"), ("L2", "Tabs"), ("⧉", "By hand"), ("B", "Close")]
        }
    }

    // MARK: Cards

    @ViewBuilder
    private func card(_ index: Int, width: CGFloat, focused: Bool) -> some View {
        switch tab {
        case .appStore:
            if storeResults.indices.contains(index) {
                let app = storeResults[index]
                let key = "store-\(app.bundleID)"
                SearchResultTile(
                    title: app.name,
                    subtitle: app.seller ?? app.genre ?? "",
                    chip: shelf(for: key, fallback: app.suggestedCategory).singular,
                    badge: adding.contains(key) ? "Adding…" : (isOnHome(bundleID: app.bundleID) ? "Added" : nil),
                    width: width,
                    focused: focused
                ) {
                    AsyncImage(url: app.iconURL) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            Image(systemName: "app.dashed").font(.system(size: width * 0.3)).foregroundStyle(Theme.text.opacity(0.4))
                        }
                    }
                }
                .contextMenu { shelfMenu(key: key) }
            }
        case .installed:
            let matches = installedMatches
            if matches.indices.contains(index) {
                let app = matches[index]
                let key = "installed-\(app.bundleID)"
                SearchResultTile(
                    title: app.name,
                    subtitle: app.bundleID,
                    chip: shelf(for: key, fallback: appShelfDefault ?? app.suggestedCategory).singular,
                    badge: adding.contains(key) ? "Adding…" : (isOnHome(bundleID: app.bundleID) ? "Added" : nil),
                    width: width,
                    focused: focused
                ) {
                    if let icon = icons[app.bundleID] {
                        Image(uiImage: icon).resizable().scaledToFill()
                    } else {
                        Image(systemName: "app.dashed").font(.system(size: width * 0.3)).foregroundStyle(Theme.text.opacity(0.4))
                    }
                }
                .onAppear { loadIcon(app.bundleID) }
                .contextMenu { shelfMenu(key: key) }
            }
        case .emulator:
            if index == 0 {
                SearchResultTile(
                    title: "Paste a launch link",
                    subtitle: "Like ARMSX2's Copy Launch Link",
                    width: width,
                    focused: focused,
                    cornerRadius: 0.12
                ) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: width * 0.26, weight: .semibold))
                        .foregroundStyle(Theme.text.opacity(0.6))
                }
            } else {
                let options = emulatorOptions
                if options.indices.contains(index - 1) {
                    let option = options[index - 1]
                    SearchResultTile(
                        title: "\(option.console.title) · \(option.emulator.title)",
                        subtitle: option.emulator.summary,
                        width: width,
                        focused: focused,
                        cornerRadius: 0.12
                    ) {
                        VStack(spacing: width * 0.04) {
                            Text(option.console.title)
                                .font(.system(size: width * 0.17, weight: .heavy, design: .rounded))
                                .foregroundStyle(Theme.text.opacity(0.8))
                                .minimumScaleFactor(0.5)
                            Text(option.emulator.title)
                                .font(.system(size: width * 0.1, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.text.opacity(0.6))
                        }
                        .padding(8)
                    }
                }
            }
        case .cloud:
            let results = cloudResults
            if results.indices.contains(index) {
                let result = results[index]
                let typed: Bool = { if case .typed = result { return true } else { return false } }()
                SearchResultTile(
                    title: typed ? "Add “\(result.name)”" : result.name,
                    subtitle: cloudSubtitle(result),
                    badge: isCloudGameAdded(result.name) ? "Added" : nil,
                    width: width,
                    focused: focused,
                    cornerRadius: 0.12
                ) {
                    VStack(spacing: width * 0.05) {
                        Image(systemName: typed ? "plus" : "cloud.fill")
                            .font(.system(size: width * 0.2, weight: .semibold))
                            .foregroundStyle(Theme.text.opacity(0.55))
                        Text(result.name)
                            .font(.system(size: max(11, width * 0.1), weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.85))
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                            .minimumScaleFactor(0.7)
                            .padding(.horizontal, 8)
                    }
                }
            }
        }
    }

    private func cloudSubtitle(_ result: CloudResult) -> String {
        switch result {
        case .game(let game): return game.available ? game.subtitle : "Under maintenance"
        case .typed: return "Not in the list; add it anyway"
        }
    }

    @ViewBuilder
    private func shelfMenu(key: String) -> some View {
        ForEach(ItemCategory.allCases.filter { $0 != .cloud }) { category in
            Button {
                shelfChoice[key] = category
            } label: {
                Label("Add to \(category.title)", systemImage: category.symbol)
            }
        }
    }

    // MARK: Helpers

    private func shelf(for key: String, fallback: ItemCategory) -> ItemCategory {
        shelfChoice[key] ?? fallback
    }

    private func isCloudGameAdded(_ name: String) -> Bool {
        let key = GFNCatalog.fold(name)
        return store.items.contains { $0.category == .cloud && GFNCatalog.fold($0.name) == key }
    }

    private func isOnHome(bundleID: String) -> Bool {
        store.items.contains { $0.method == .bundleID && $0.target.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    private func loadIcon(_ bundleID: String) {
        guard icons[bundleID] == nil, let icon = InstalledApps.icon(bundleID: bundleID) else { return }
        icons[bundleID] = icon
    }

    private func loadInstalledIfNeeded() {
        guard !installedLoaded else { return }
        installedLoaded = true
        installed = InstalledApps.list() ?? []
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        let term = query
        guard !term.isEmpty else {
            storeResults = []
            searching = false
            return
        }
        searching = true
        searchTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            let found = await AppCatalog.search(term)
            guard !Task.isCancelled else { return }
            storeResults = found
            searching = false
            focus = 0
        }
    }

    // MARK: Adding

    private func add(at index: Int) {
        switch tab {
        case .appStore:
            if storeResults.indices.contains(index) { addStoreApp(storeResults[index]) }
        case .installed:
            let matches = installedMatches
            if matches.indices.contains(index) { addInstalledApp(matches[index]) }
        case .emulator:
            if index == 0 {
                addFromPastedLink()
            } else {
                let options = emulatorOptions
                if options.indices.contains(index - 1) { addEmulatorGame(options[index - 1]) }
            }
        case .cloud:
            let results = cloudResults
            if results.indices.contains(index) { addCloudGame(results[index]) }
        }
    }

    /// A GeForce NOW game for the Cloud tab. Art comes from SteamGridDB by name.
    private func addCloudGame(_ result: CloudResult) {
        let name = result.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if isCloudGameAdded(name) {
            Haptics.bump()
            nav.showToast("\(name) is already in Cloud.")
            return
        }
        var item = LauncherItem(name: name, category: .cloud, method: .cloudGear, target: "")
        // Both IDs GeForce NOW's direct launch needs, when the catalog has them.
        if case .game(let game) = result {
            if let appID = game.appID { item.cloudGameID = appID }
            if let variant = GFNGame.preferred(game.variants) {
                item.cloudCmsID = variant.id
                item.cloudStore = variant.store
            }
        }
        store.upsert(item)
        Haptics.select()
        nav.showToast("Added \(name) to Cloud.")
        let id = item.id
        Task { @MainActor in await ArtFetcher.shared.fillIn(id, store: store) }
    }

    private func addStoreApp(_ app: StoreApp) {
        let key = "store-\(app.bundleID)"
        guard !adding.contains(key) else { return }
        if isOnHome(bundleID: app.bundleID) {
            Haptics.bump()
            nav.showToast("\(app.name) is already in Games.")
            return
        }
        let category = shelf(for: key, fallback: app.suggestedCategory)
        adding.insert(key)
        Haptics.select()
        Task { @MainActor in
            var item = LauncherItem(name: app.name, category: category, method: .bundleID, target: app.bundleID)
            if let icon = await AppCatalog.icon(for: app) {
                store.setArt(icon, for: item.id)
                item.hasArt = true
            }
            store.upsert(item)
            adding.remove(key)
            nav.showToast("Added \(app.name) to \(category.title).")
            if category.isPlayable {
                await ArtFetcher.shared.fillIn(item.id, store: store)
            }
        }
    }

    private func addInstalledApp(_ app: InstalledApp) {
        let key = "installed-\(app.bundleID)"
        guard !adding.contains(key) else { return }
        if isOnHome(bundleID: app.bundleID) {
            Haptics.bump()
            nav.showToast("\(app.name) is already in Games.")
            return
        }
        let chosen = shelfChoice[key]
        adding.insert(key)
        Haptics.select()
        Task { @MainActor in
            // App Store apps get their store icon and shelf; sideloaded ones use their own icon.
            let listing = await AppCatalog.lookup(bundleID: app.bundleID)
            // From a console shelf (nx2apple games on Switch), it's a game for that console.
            let category = console != nil ? ItemCategory.game
                : (chosen ?? appShelfDefault ?? listing?.suggestedCategory ?? app.suggestedCategory)
            var item = LauncherItem(name: listing?.name ?? app.name, category: category, method: .bundleID, target: app.bundleID)
            if let console { item.platform = console.rawValue }
            var icon: UIImage?
            if let listing { icon = await AppCatalog.icon(for: listing) }
            if icon == nil { icon = icons[app.bundleID] ?? InstalledApps.icon(bundleID: app.bundleID) }
            if let icon {
                store.setArt(icon, for: item.id)
                item.hasArt = true
            }
            store.upsert(item)
            adding.remove(key)
            nav.showToast("Added \(item.name) to \(console?.title ?? category.title).")
            if category.isPlayable {
                await ArtFetcher.shared.fillIn(item.id, store: store)
            }
        }
    }

    private func addRewindBoxGame(_ console: GameConsole) {
        let title = query
        guard !title.isEmpty else {
            Haptics.bump()
            nav.showToast("Type the game's name first.")
            openKeyboard()
            return
        }
        let exists = store.items.contains {
            $0.method == .rewindBox && $0.platform == console.rawValue
                && $0.target.caseInsensitiveCompare(title) == .orderedSame
        }
        if exists {
            Haptics.bump()
            nav.showToast("\(title) (\(console.title)) is already in Games.")
            return
        }
        var item = LauncherItem(name: title, category: .game, method: .rewindBox, target: title)
        item.platform = console.rawValue
        store.upsert(item)
        Haptics.select()
        nav.showToast("Added \(title) (\(console.title)) to Games.")
        let id = item.id
        Task { @MainActor in await ArtFetcher.shared.fillIn(id, store: store) }
    }

    /// What Emulator game says under the heading, for the shelf's console.
    private var emulatorNote: String {
        switch console {
        case .ps2?:
            return "ARMSX2: best is its own link. In ARMSX2, hold the game › Copy Launch Link, then pick Paste a launch link here. Or type the game's file name as ARMSX2 lists it (like Ratchet & Clank.iso)."
        case .nintendoSwitch?:
            return "nx2apple games are their own apps: add them from Installed (they'll go on Switch). MeloNX tiles open MeloNX, where you pick the game; if MeloNX gives you a game link, paste it instead."
        case .wii?, .gc?:
            return "Dolphin has no game links, so the tile opens Dolphin and you pick the game there. RewindBox games start straight away once your RewindBox build has the DuoHome patch."
        default:
            return "Pick the emulator and console; the game goes on that console's shelf. ARMSX2 links start the game (hold it in ARMSX2 › Copy Launch Link, then Paste a launch link). MeloNX and Dolphin tiles open the emulator."
        }
    }

    /// A tile from a launch link on the clipboard: its emulator and console from the link's
    /// scheme (or the shelf's console), and its name from the link or the typed text.
    private func addFromPastedLink() {
        let text = UIPasteboard.general.url?.absoluteString ?? UIPasteboard.general.string ?? ""
        guard let link = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), link.scheme != nil else {
            Haptics.bump()
            nav.showToast("Copy a game's launch link first. In ARMSX2: hold the game › Copy Launch Link.")
            return
        }
        let emulator = Emulator.from(link: link)
        let linkConsole: GameConsole? = {
            if let raw = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?
                .first(where: { $0.name.lowercased() == "console" })?.value,
               let match = GameConsole(rawValue: raw.lowercased()) { return match }
            if let emulator, emulator.consoles.count == 1 { return emulator.consoles.first }
            return nil
        }()
        let name = query.isEmpty ? (Emulator.gameName(from: link) ?? "") : query
        guard !name.isEmpty else {
            Haptics.bump()
            nav.showToast("Type the game's name, then paste the link again.")
            openKeyboard()
            return
        }
        var item = LauncherItem(name: name, category: .game, method: .url, target: link.absoluteString)
        if let chosen = linkConsole ?? console { item.platform = chosen.rawValue }
        addGameTile(item)
    }

    /// A game for an emulator and console, opened the way that emulator allows.
    private func addEmulatorGame(_ option: EmulatorOption) {
        if option.emulator == .rewindBox {
            addRewindBoxGame(option.console)
            return
        }
        let typed = query
        guard !typed.isEmpty else {
            Haptics.bump()
            nav.showToast("Type the game's name first.")
            openKeyboard()
            return
        }
        var item: LauncherItem
        switch option.emulator {
        case .armsx2:
            // The typed text goes in the link as the file name; the tile's name drops the extension.
            let name = Emulator.looksLikeFileName(typed) ? (typed as NSString).deletingPathExtension : typed
            item = LauncherItem(name: name, category: .game, method: .url, target: Emulator.armsx2Link(fileName: typed))
        case .melonx:
            item = LauncherItem(name: typed, category: .game, method: .url, target: "melonx://")
        case .dolphin, .rewindBox:
            loadInstalledIfNeeded()
            let apps = installed ?? InstalledApps.list() ?? []
            guard let app = option.emulator.installedApp(in: apps) else {
                // Not found: open the editor so the bundle ID can be filled in.
                var blank = LauncherItem(name: typed, category: .game, method: .bundleID, target: "")
                blank.platform = option.console.rawValue
                Haptics.bump()
                nav.showToast("Couldn't find \(option.emulator.title) on this iPhone. Fill in its bundle ID.")
                nav.editing = blank
                return
            }
            item = LauncherItem(name: typed, category: .game, method: .bundleID, target: app.bundleID)
        }
        item.platform = option.console.rawValue
        addGameTile(item)
        if option.emulator == .armsx2 && !Emulator.looksLikeFileName(typed) {
            nav.showToast("Added \(item.name) to PS2. If it doesn't start, paste ARMSX2's launch link into the tile (X).")
        }
    }

    /// Saves an emulator game tile, unless the same game is already on that console's shelf.
    private func addGameTile(_ item: LauncherItem) {
        let exists = store.items.contains {
            $0.platform == item.platform && $0.name.caseInsensitiveCompare(item.name) == .orderedSame
        }
        if exists {
            Haptics.bump()
            nav.showToast("\(item.name) is already on \(item.console?.title ?? "Games").")
            return
        }
        store.upsert(item)
        Haptics.select()
        nav.showToast("Added \(item.name) to \(item.console?.title ?? "Games").")
        let id = item.id
        Task { @MainActor in await ArtFetcher.shared.fillIn(id, store: store) }
    }

    private func addManually() {
        var item = LauncherItem.blank()
        if tab == .cloud || defaultCategory == .cloud {
            // A cloud game typed in by hand opens in CloudGear.
            item.category = .cloud
            item.method = .cloudGear
        } else if let defaultCategory {
            item.category = defaultCategory
        }
        Haptics.select()
        nav.editing = item
    }

    // MARK: Navigation

    private func select(_ newTab: Tab) {
        guard newTab != tab else { return }
        tab = newTab
        focus = 0
        Haptics.tab()
        switch newTab {
        case .appStore: scheduleSearch()
        case .installed: loadInstalledIfNeeded()
        case .emulator: break
        case .cloud:
            updateCloudMatches()
            Task { @MainActor in await catalog.load() }
        }
    }

    private func switchTab(by delta: Int) {
        let all = Tab.allCases
        let index = (tab.rawValue + delta + all.count) % all.count
        select(all[index])
    }

    private func cycleShelf(at index: Int) {
        let key: String
        let fallback: ItemCategory
        switch tab {
        case .appStore:
            guard storeResults.indices.contains(index) else { return }
            key = "store-\(storeResults[index].bundleID)"
            fallback = storeResults[index].suggestedCategory
        case .installed:
            let matches = installedMatches
            guard matches.indices.contains(index) else { return }
            key = "installed-\(matches[index].bundleID)"
            fallback = appShelfDefault ?? matches[index].suggestedCategory
        case .emulator, .cloud:
            return
        }
        let all = ItemCategory.allCases.filter { $0 != .cloud }
        let current = shelf(for: key, fallback: fallback)
        let next = all[((all.firstIndex(of: current) ?? 0) + 1) % all.count]
        shelfChoice[key] = next
        Haptics.tick()
    }

    private func showResults() {
        guard resultCount > 0 else {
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
        withAnimation(.easeInOut(duration: 0.2)) { nav.showAddApps = false }
    }

    // MARK: Controller

    private func handle(_ button: PadButton) {
        if systemEditing {
            if button == .b || button == .y { systemEditing = false }
            return
        }
        switch button {
        case .l2:
            switchTab(by: -1)
            return
        case .r2:
            switchTab(by: 1)
            return
        case .options:
            addManually()
            return
        default:
            break
        }

        if keyboardVisible {
            switch keyboard.handle(button) {
            case .submit: showResults()
            case .close: closeKeyboard()
            default: break
            }
            return
        }

        guard resultCount > 0 else {
            switch button {
            case .b: close()
            case .x, .y, .up, .a: openKeyboard()
            case .l1: switchTab(by: -1)
            case .r1: switchTab(by: 1)
            default: break
            }
            return
        }

        switch button {
        case .left, .right, .up, .down:
            switch GridFocus.move(focus, by: button, count: resultCount, columns: gridColumns) {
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
        case .a: add(at: focus)
        case .y: cycleShelf(at: focus)
        case .x: openKeyboard()
        case .b: close()
        default: break
        }
    }
}
