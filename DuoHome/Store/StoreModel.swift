import Combine
import Foundation

/// Everything the Store tab shows: each store's rows, every game it knows about, the controller
/// marks, the Wishlist and the prices DuoHome has seen.
///
/// - App Store: rows come from Apple's Games and Arcade pages and the chart feed. Games are
///   looked up 100 at a time (price, rating, categories), cached for a day. Controller marks come
///   from each game's product page, read once and cached for a week, plus every game in Apple's
///   Great With Controllers list. Category rows load when they come near the screen.
/// - Steam on GeForce NOW: NVIDIA's list gives the games (its Steam copies); Steam gives their
///   prices, reviews and controller support, 150 games a request, cached for a day.
///
/// Each store loads on its own and fails on its own, so one being down never blanks the other.
@MainActor
final class StoreModel: ObservableObject {
    static let shared = StoreModel()

    enum LoadState: Equatable {
        case idle
        case loading(String)
        case ready
        case failed(String)
    }

    @Published private(set) var appState: LoadState = .idle
    @Published private(set) var steamState: LoadState = .idle
    /// Rows that come straight from the sources (the Wishlist and Price Drops rows are added
    /// when the page asks, see `rows(for:)`).
    @Published private(set) var appRowsBase: [StoreRow] = []
    @Published private(set) var steamRowsBase: [StoreRow] = []
    /// Every game either store has shown, by ID ("app:…", "steam:…").
    @Published private(set) var games: [String: StoreGame] = [:]
    @Published private(set) var wishlist: [WishlistEntry] = []
    /// Steam games on your account (Settings › Store).
    @Published private(set) var ownedSteam: Set<Int> = []
    /// App Store games waiting for (or in) their controller check.
    @Published private(set) var pendingChecks = 0
    /// Show only controller games, unless a grid's filter says otherwise.
    @Published var controllerOnly: Bool = StoreSettings.controllerOnly {
        didSet { StoreSettings.controllerOnly = controllerOnly }
    }

    /// GeForce NOW's Steam copies, by Steam app ID.
    private(set) var gfnSteam: [Int: GFNMatch] = [:]

    struct GFNMatch {
        let game: GFNGame
        let variant: GFNVariant
    }

    // App Store bookkeeping
    private var controllerListIDs: Set<Int> = []
    private var duoListIDs: Set<Int> = []
    private var marks: [Int: Mark] = [:]
    private var appFetchedAt: [Int: Date] = [:]
    private var prices: [Int: PriceRecord] = [:]
    /// IDs Apple's lookup didn't return here, so they aren't asked for again this session.
    private var notInStore: Set<Int> = []
    private var lookupQueue: [Int] = []
    private var lookupQueued: Set<Int> = []
    private var lookingUp: Set<Int> = []
    private var lookupRunning = false
    private var checkQueue: [Int] = []
    private var checking: Set<Int> = []
    private var failedChecks: [Int: Int] = [:]
    private var loadingRows: Set<String> = []
    /// Rows whose games have been asked for (lookups and checks).
    private var preparedRows: Set<String> = []
    private var listsFetchedAt: Date?

    // Steam bookkeeping
    private var steamFetchedAt: Date?
    private var topSellerIDs: [Int] = []
    private var newReleaseIDs: [Int] = []
    private var seen = SeenRecord(baseline: Date(), firstSeen: [:])
    private var steamDetailsLoaded: Set<Int> = []

    private var saveTask: Task<Void, Never>?

    private struct Mark: Codable {
        var controller: Bool
        var checkedAt: Date
    }

    /// When each Steam game on GeForce NOW was first seen, for New on GeForce NOW.
    private struct SeenRecord: Codable {
        var baseline: Date
        var firstSeen: [String: Date]
    }

    private static let day: TimeInterval = 24 * 3600
    private static let markLifetime: TimeInterval = 7 * day
    private static let listsLifetime: TimeInterval = 6 * 3600
    private static let maxChecks = 3

    var country: String { StoreSettings.country }

    private init() {
        loadDisk()
    }

    // MARK: - Queries

    func state(for kind: StoreKind) -> LoadState {
        kind == .appStore ? appState : steamState
    }

    func game(_ id: String) -> StoreGame? {
        games[id] ?? wishlist.first { $0.id == id }?.game
    }

    /// The default controller filter for rows (Settings › Store › Show only controller games).
    var rowFilter: ControllerFilter { controllerOnly ? .supported : .any }

    /// A store's rows, with the Wishlist and Price Drops rows where they belong.
    func rows(for kind: StoreKind) -> [StoreRow] {
        var rows = kind == .appStore ? appRowsBase : steamRowsBase
        var extra: [StoreRow] = []
        let wished = wishlist.filter { $0.game.kind == kind }
            .sorted { ($0.droppedAt ?? .distantPast, $0.addedAt) > ($1.droppedAt ?? .distantPast, $1.addedAt) }
            .map(\.id)
        if !wished.isEmpty {
            extra.append(StoreRow(id: "\(kind.idPrefix)-wishlist", title: "Your Wishlist", kind: kind,
                                  gameIDs: wished, orderName: "Price drops first", showsEverything: true))
        }
        if kind == .appStore {
            let recent = Date().addingTimeInterval(-30 * Self.day)
            let drops = prices.filter { $0.value.previous != nil && ($0.value.droppedAt ?? .distantPast) > recent }
                .sorted { ($0.value.droppedAt ?? .distantPast) > ($1.value.droppedAt ?? .distantPast) }
                .map { StoreGame.id(.appStore, $0.key) }
            if !drops.isEmpty {
                extra.append(StoreRow(id: "app-drops", title: "Price Drops", kind: .appStore, gameIDs: drops,
                                      orderName: "Newest drop first"))
            }
        }
        // After Apple's two picks (App Store) or On Sale (Steam).
        let at = min(kind == .appStore ? 2 : 1, rows.count)
        rows.insert(contentsOf: extra, at: at)
        return rows
    }

    /// What a row shows: its games in order, without the ones the default filter hides.
    func visibleGames(in row: StoreRow) -> [StoreGame] {
        let filter = row.showsEverything ? ControllerFilter.any : rowFilter
        return row.gameIDs.compactMap { game($0) }.filter { game in
            if row.gamesOnly && (!game.hasDetails || game.genres.isEmpty) { return false }
            return filter.matches(game)
        }
    }

    /// App Store games in a row waiting for (or in) their controller check.
    func checkingCount(in row: StoreRow) -> Int {
        guard row.kind == .appStore, controllerOnly, !row.showsEverything, pendingChecks > 0 else { return 0 }
        let busy = Set(checkQueue).union(checking)
        return row.gameIDs.reduce(0) { count, id in
            count + ((Self.appID(id).map { busy.contains($0) } ?? false) ? 1 : 0)
        }
    }

    /// App Store games in a row nobody has checked yet (Show all checks them).
    func uncheckedCount(in row: StoreRow) -> Int {
        guard row.kind == .appStore, controllerOnly, !row.showsEverything else { return 0 }
        return row.gameIDs.reduce(0) { count, id in
            guard let appID = Self.appID(id), !notInStore.contains(appID), (failedChecks[appID] ?? 0) < 2 else { return count }
            return count + ((games[id]?.controller ?? .unknown) == .unknown ? 1 : 0)
        }
    }

    /// The row may still fill in: it's loading, waiting for checks, or hasn't been looked at yet.
    func rowNeedsWork(_ row: StoreRow) -> Bool {
        if !row.loaded || isLoading(row) { return true }
        guard row.kind == .appStore, controllerOnly, !row.showsEverything else { return false }
        if !preparedRows.contains(row.id) { return true }
        return checkingCount(in: row) > 0
    }

    /// A category row's charts are on their way.
    func isLoading(_ row: StoreRow) -> Bool {
        loadingRows.contains(row.id)
    }

    func isWishlisted(_ id: String) -> Bool {
        wishlist.contains { $0.id == id }
    }

    func wishlistEntry(_ id: String) -> WishlistEntry? {
        wishlist.first { $0.id == id }
    }

    func owns(_ game: StoreGame) -> Bool {
        game.kind == .steam && ownedSteam.contains(game.storeID)
    }

    /// Category or genre names among some games, most common first.
    func categories(in list: [StoreGame]) -> [String] {
        var counts: [String: Int] = [:]
        for game in list {
            for name in game.genres where name != "Games" { counts[name, default: 0] += 1 }
        }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }

    /// The price DuoHome saw before an App Store game's latest drop.
    func priceDrop(for game: StoreGame) -> Double? {
        if let entry = wishlistEntry(game.id), let from = entry.dropFrom { return from }
        guard game.kind == .appStore, let record = prices[game.storeID], let previous = record.previous,
              let droppedAt = record.droppedAt, droppedAt > Date().addingTimeInterval(-30 * Self.day) else { return nil }
        return previous
    }

    // MARK: - Filtering and sorting

    func filter(_ list: [StoreGame], with filters: StoreFilters) -> [StoreGame] {
        list.filter { game in
            if let store = filters.store, game.kind != store { return false }
            if let category = filters.category, !game.genres.contains(category) { return false }
            if !filters.price.matches(game) { return false }
            if !filters.controller.matches(game) { return false }
            if !filters.duo.matches(game) { return false }
            if filters.minStars > 0 && (game.rating ?? 0) < filters.minStars { return false }
            if filters.minRatings > 0 && (game.ratingCount ?? 0) < filters.minRatings { return false }
            if filters.minReviewPercent > 0 {
                guard let percent = game.reviewPercent, (game.reviewCount ?? 0) >= 10,
                      percent >= filters.minReviewPercent else { return false }
            }
            switch filters.owned {
            case .any: break
            case .owned: if !owns(game) { return false }
            case .notOwned: if owns(game) { return false }
            }
            return true
        }
    }

    func sort(_ list: [StoreGame], by sort: StoreSort) -> [StoreGame] {
        func name(_ a: StoreGame, _ b: StoreGame) -> Bool {
            a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
        switch sort {
        case .rowOrder:
            return list
        case .name:
            return list.sorted(by: name)
        case .rating:
            return list.sorted {
                let a = ratingScore($0), b = ratingScore($1)
                return a != b ? a > b : name($0, $1)
            }
        case .reviews:
            return list.sorted {
                let a = reviewScore($0), b = reviewScore($1)
                return a != b ? a > b : name($0, $1)
            }
        case .discount:
            return list.sorted {
                $0.discountPercent != $1.discountPercent ? $0.discountPercent > $1.discountPercent : reviewScore($0) > reviewScore($1)
            }
        case .price:
            // Free first, unknown prices last.
            return list.sorted {
                let a = $0.isArcade ? 0.001 : ($0.price ?? .greatestFiniteMagnitude)
                let b = $1.isArcade ? 0.001 : ($1.price ?? .greatestFiniteMagnitude)
                return a != b ? a < b : name($0, $1)
            }
        case .newest:
            return list.sorted {
                let a = $0.releaseDate ?? .distantPast, b = $1.releaseDate ?? .distantPast
                return a != b ? a > b : name($0, $1)
            }
        }
    }

    /// Stars, nudged down when only a few people rated it.
    private func ratingScore(_ game: StoreGame) -> Double {
        guard let rating = game.rating else { return 0 }
        let count = game.ratingCount ?? 0
        return rating - (count < 50 ? 1 : count < 1000 ? 0.3 : 0)
    }

    /// % positive, nudged down when few people reviewed it.
    private func reviewScore(_ game: StoreGame) -> Double {
        guard let percent = game.reviewPercent else { return 0 }
        let count = game.reviewCount ?? 0
        return Double(percent) - (count < 50 ? 30 : count < 500 ? 8 : 0)
    }

    // MARK: - Loading

    func load(_ kind: StoreKind, force: Bool = false) async {
        switch kind {
        case .appStore: await loadAppStore(force: force)
        case .steam: await loadSteam(force: force)
        }
    }

    private func loadAppStore(force: Bool) async {
        if case .loading = appState { return }
        let fresh = listsFetchedAt.map { Date().timeIntervalSince($0) < Self.listsLifetime } ?? false
        if !force && fresh && !appRowsBase.isEmpty {
            appState = .ready
            prepareFirstRows(.appStore)
            return
        }
        appState = .loading("Reading the App Store…")
        let cc = country
        async let gamesPage = AppStoreAPI.shelves(path: "iphone/games", country: cc)
        async let arcadePage = AppStoreAPI.shelves(path: "iphone/arcade", country: cc)
        async let topFree = AppStoreAPI.chart(.topFree, genre: AppStoreAPI.gamesGenre, country: cc)
        async let topPaid = AppStoreAPI.chart(.topPaid, genre: AppStoreAPI.gamesGenre, country: cc)
        async let topGrossing = AppStoreAPI.chart(.topGrossing, genre: AppStoreAPI.gamesGenre, country: cc)
        async let newApps = AppStoreAPI.chart(.newApps, genre: AppStoreAPI.gamesGenre, country: cc)
        let shelves = await gamesPage
        let arcade = await arcadePage
        let free = await topFree
        let paid = await topPaid
        let grossing = await topGrossing
        let newest = await newApps

        // Apple's two picks, in full (50 each) from their See All lists.
        let controllerShelf = shelves?.first { $0.title.localizedCaseInsensitiveContains("Controller") }
        let duoShelf = shelves?.first { $0.title.localizedCaseInsensitiveContains("iPhone Duo") }
        async let controllerRoom = AppStoreAPI.room(controllerShelf?.roomID ?? AppStoreAPI.controllerRoomID, country: cc)
        async let duoRoom = AppStoreAPI.room(duoShelf?.roomID ?? AppStoreAPI.duoRoomID, country: cc)
        let controllerGames = (await controllerRoom) ?? controllerShelf?.games ?? []
        let duoGames = (await duoRoom) ?? duoShelf?.games ?? []

        guard shelves != nil || free != nil || paid != nil || !controllerGames.isEmpty else {
            appState = appRowsBase.isEmpty
                ? .failed("Couldn't reach the App Store. Apple's pages and charts didn't answer; check the connection and try again.")
                : .ready
            return
        }

        if !controllerGames.isEmpty { controllerListIDs = Set(controllerGames.map(\.storeID)) }
        if !duoGames.isEmpty { duoListIDs = Set(duoGames.map(\.storeID)) }

        var rows: [StoreRow] = []
        var seeds: [StoreGame] = []
        var usedTitles = Set<String>()
        func add(_ id: String, _ title: String, _ list: [StoreGame]?, roomID: String? = nil,
                 gamesOnly: Bool = false, orderName: String = "Row order") {
            guard let list, !list.isEmpty else { return }
            seeds += list
            usedTitles.insert(title.lowercased())
            rows.append(StoreRow(id: id, title: title, kind: .appStore, gameIDs: list.map(\.id), roomID: roomID,
                                 gamesOnly: gamesOnly, orderName: orderName))
        }

        add("app-controllers", "Great With Controllers", controllerGames, orderName: "Apple's order")
        add("app-duo", "Great Games on iPhone Duo", duoGames, orderName: "Apple's order")
        add("app-topfree", "Top Free Games", free, orderName: "Chart position")
        add("app-toppaid", "Top Paid Games", paid, orderName: "Chart position")
        add("app-topgrossing", "Top Grossing Games", grossing, orderName: "Chart position")
        if let newLove = shelves?.first(where: { $0.title.localizedCaseInsensitiveContains("New Games We Love") }) {
            add("app-newlove", newLove.title, newLove.games, roomID: newLove.roomID, orderName: "Apple's order")
        }
        add("app-new", "New Games", newest, gamesOnly: true, orderName: "Newest first")
        if let arcade {
            var seen = Set<Int>()
            var list: [StoreGame] = []
            for shelf in arcade {
                for var game in shelf.games where seen.insert(game.storeID).inserted {
                    game.isArcade = true
                    list.append(game)
                }
            }
            add("app-arcade", "Apple Arcade", list, orderName: "Apple's order")
        }
        // The rest of Apple's Games page: Must-Play, What We're Playing, Indie Games We Love…
        // Its Top Free and Top Paid shelves are the charts above.
        for shelf in shelves ?? [] {
            let key = shelf.title.lowercased()
            guard !usedTitles.contains(key), shelf.games.count >= 4,
                  key != "top free games", key != "top paid games",
                  !key.contains("controller"), !key.contains("iphone duo") else { continue }
            add("app-ed-\(StoreModel.slug(shelf.title))", shelf.title, shelf.games, roomID: shelf.roomID,
                orderName: "Apple's order")
        }
        for category in AppStoreAPI.categories {
            rows.append(StoreRow(id: "app-cat-\(category.genre)", title: category.name, kind: .appStore, gameIDs: [],
                                 chartGenre: category.genre, loaded: false, orderName: "Chart position"))
        }

        merge(seeds, full: false)
        appRowsBase = rows
        listsFetchedAt = Date()
        appState = .ready
        scheduleSave()
        prepareFirstRows(.appStore)
    }

    private func loadSteam(force: Bool) async {
        if case .loading = steamState { return }
        let fresh = steamFetchedAt.map { Date().timeIntervalSince($0) < Self.day } ?? false
        if !force && fresh && !steamRowsBase.isEmpty {
            steamState = .ready
            return
        }
        steamState = .loading("Reading GeForce NOW's games…")
        let catalog = GFNCatalog.shared
        await catalog.load()
        var matches: [Int: GFNMatch] = [:]
        for game in catalog.games {
            for variant in game.variants where variant.store == "Steam" && variant.available {
                if let appID = variant.steamAppID, matches[appID] == nil {
                    matches[appID] = GFNMatch(game: game, variant: variant)
                }
            }
        }
        guard !matches.isEmpty else {
            steamState = steamRowsBase.isEmpty
                ? .failed("Couldn't read NVIDIA's GeForce NOW game list. Check the connection and try again.")
                : .ready
            return
        }
        gfnSteam = matches
        noteSeen(Set(matches.keys))

        let cc = country
        let cached = force ? nil : Self.readSteamCache(country: cc)
        var list: [StoreGame]
        if let cached, !cached.games.isEmpty {
            list = cached.games
            steamFetchedAt = cached.fetchedAt
            // Games NVIDIA added since: just those.
            let have = Set(list.map(\.storeID))
            let missing = matches.keys.filter { !have.contains($0) }.sorted()
            if !missing.isEmpty && missing.count <= 300 {
                let tags = await Self.loadTagNames()
                for start in stride(from: 0, to: missing.count, by: SteamAPI.batchSize) {
                    let batch = Array(missing[start..<min(start + SteamAPI.batchSize, missing.count)])
                    if let more = await SteamAPI.items(appIDs: batch, country: cc, tags: tags) { list += more }
                }
            }
        } else {
            let tags = await Self.loadTagNames()
            let ids = matches.keys.sorted()
            var fetched: [StoreGame] = []
            var failures = 0
            let batches = stride(from: 0, to: ids.count, by: SteamAPI.batchSize).map {
                Array(ids[$0..<min($0 + SteamAPI.batchSize, ids.count)])
            }
            for (index, batch) in batches.enumerated() {
                steamState = .loading("Reading Steam prices… \(index + 1) of \(batches.count)")
                if let games = await SteamAPI.items(appIDs: batch, country: cc, tags: tags) {
                    fetched += games
                } else {
                    failures += 1
                }
            }
            if fetched.isEmpty {
                steamState = steamRowsBase.isEmpty
                    ? .failed("Steam's store didn't answer, so prices and reviews can't be shown. Try again in a minute.")
                    : .ready
                return
            }
            list = fetched
            if failures == 0 {
                Self.writeSteamCache(fetched, country: cc)
                steamFetchedAt = Date()
            }
        }

        // NVIDIA's genres, and games Steam had nothing on, from the list.
        var byID: [Int: StoreGame] = [:]
        for game in list { byID[game.storeID] = game }
        for (appID, match) in matches {
            var game = byID[appID] ?? StoreGame(kind: .steam, storeID: appID, name: match.game.title)
            game.genres = match.game.genres
            if game.developer.isEmpty { game.developer = match.game.publisher ?? "" }
            byID[appID] = game
        }
        // Keep page details (description, screenshots) already read this session.
        var updated = games
        for (_, var game) in byID {
            if let existing = updated[game.id], existing.details != nil {
                game.details = existing.details
                game.screenshots = existing.screenshots
            }
            updated[game.id] = game
        }
        games = updated

        async let sellers = SteamAPI.topSellers(country: cc)
        async let releases = SteamAPI.newReleases(country: cc)
        topSellerIDs = (await sellers) ?? topSellerIDs
        newReleaseIDs = (await releases) ?? newReleaseIDs
        await loadOwned(force: false)
        buildSteamRows()
        steamState = .ready
        scheduleSave()
    }

    private func buildSteamRows() {
        let all = gfnSteam.keys.compactMap { games[StoreGame.id(.steam, $0)] }
        func ids(_ list: [StoreGame]) -> [String] { list.map(\.id) }
        var rows: [StoreRow] = []
        func add(_ id: String, _ title: String, _ list: [StoreGame], orderName: String) {
            guard !list.isEmpty else { return }
            rows.append(StoreRow(id: id, title: title, kind: .steam, gameIDs: ids(list), orderName: orderName))
        }
        add("steam-sale", "On Sale", sort(all.filter(\.onSale), by: .discount), orderName: "Biggest discount first")
        let onGFN = Set(gfnSteam.keys)
        let sellers = topSellerIDs.filter { onGFN.contains($0) }.compactMap { games[StoreGame.id(.steam, $0)] }
        add("steam-top", "Top Sellers", sellers, orderName: "Steam's order")
        // Steam's own New Releases first, then anything on GeForce NOW out in the last six months.
        let cutoff = Date().addingTimeInterval(-182 * Self.day)
        var newList = newReleaseIDs.filter { onGFN.contains($0) }.compactMap { games[StoreGame.id(.steam, $0)] }
        let recent = sort(all.filter { ($0.releaseDate ?? .distantPast) > cutoff && !$0.comingSoon }, by: .newest)
        for game in recent where !newList.contains(where: { $0.id == game.id }) { newList.append(game) }
        add("steam-new", "New Releases", newList, orderName: "Newest first")
        let newOnGFN = seen.firstSeen
            .filter { $0.value > seen.baseline.addingTimeInterval(60) && $0.value > Date().addingTimeInterval(-60 * Self.day) }
            .sorted { $0.value > $1.value }
            .compactMap { Int($0.key) }
            .filter { onGFN.contains($0) }
            .compactMap { games[StoreGame.id(.steam, $0)] }
        add("steam-gfn-new", "New on GeForce NOW", newOnGFN, orderName: "Newest first")
        if !ownedSteam.isEmpty {
            let owned = sort(all.filter { ownedSteam.contains($0.storeID) }, by: .reviews)
            if !owned.isEmpty {
                rows.append(StoreRow(id: "steam-owned", title: "In Your Library", kind: .steam, gameIDs: owned.map(\.id),
                                     orderName: "Best reviewed first", showsEverything: true))
            }
        }
        add("steam-free", "Free to Play", sort(all.filter(\.isFree), by: .reviews), orderName: "Best reviewed first")
        add("steam-controller", "Great With a Controller", sort(all.filter { $0.controller == .full }, by: .reviews),
            orderName: "Best reviewed first")
        var genreCounts: [String: Int] = [:]
        for game in all { for genre in game.genres { genreCounts[genre, default: 0] += 1 } }
        for (genre, count) in genreCounts.sorted(by: { $0.value > $1.value }) where count >= 3 && genre != "Free To Play" {
            add("steam-genre-\(StoreModel.slug(genre))", genre, sort(all.filter { $0.genres.contains(genre) }, by: .reviews),
                orderName: "Best reviewed first")
        }
        steamRowsBase = rows
    }

    /// Looks up and checks the rows near the one in focus (in the list the page shows); loads
    /// category rows' charts.
    func prepare(rowsAround index: Int, in rows: [StoreRow]) {
        guard !rows.isEmpty else { return }
        let lower = max(0, index - 1), upper = min(rows.count - 1, index + 2)
        guard lower <= upper else { return }
        // The focused row first, so its checks go to the front of the queue last.
        for row in rows[lower...upper] where row.id != rows[min(index, rows.count - 1)].id {
            prepare(row, priority: false)
        }
        prepare(rows[min(index, rows.count - 1)], priority: true)
    }

    private func prepareFirstRows(_ kind: StoreKind) {
        prepare(rowsAround: 0, in: rows(for: kind))
    }

    func prepare(_ row: StoreRow, priority: Bool) {
        guard row.kind == .appStore else { return }
        if !row.loaded, let genre = row.chartGenre {
            loadCategoryRow(row.id, genre: genre)
            return
        }
        if preparedRows.insert(row.id).inserted { objectWillChange.send() }
        let ids = row.gameIDs.compactMap(Self.appID)
        requestLookups(ids)
        if controllerOnly { requestChecks(Array(ids.prefix(60)), priority: priority) }
    }

    /// The games in a grid (Show all, search): looked up, and checked if the grid wants
    /// controller games.
    func prepare(gridIDs: [String], checks: Bool) {
        let ids = gridIDs.compactMap(Self.appID)
        guard !ids.isEmpty else { return }
        requestLookups(ids)
        if checks { requestChecks(ids, priority: true) }
    }

    private func loadCategoryRow(_ rowID: String, genre: Int) {
        guard !loadingRows.contains(rowID) else { return }
        loadingRows.insert(rowID)
        objectWillChange.send()
        let cc = country
        Task { @MainActor in
            async let paid = AppStoreAPI.chart(.topPaid, genre: genre, country: cc)
            async let free = AppStoreAPI.chart(.topFree, genre: genre, country: cc)
            let paidList = (await paid) ?? []
            let freeList = (await free) ?? []
            // Paid and free, taking turns: paid games tend to be the ones with controller support.
            var merged: [StoreGame] = []
            var seen = Set<Int>()
            for index in 0..<max(paidList.count, freeList.count) {
                for list in [paidList, freeList] where index < list.count {
                    if seen.insert(list[index].storeID).inserted { merged.append(list[index]) }
                }
            }
            merge(merged, full: false)
            loadingRows.remove(rowID)
            if let i = appRowsBase.firstIndex(where: { $0.id == rowID }) {
                appRowsBase[i].gameIDs = merged.map(\.id)
                appRowsBase[i].loaded = !merged.isEmpty
                if !merged.isEmpty { prepare(appRowsBase[i], priority: true) }
            }
            scheduleSave()
        }
    }

    /// Show all on an Apple row: its full list (See All).
    func loadRoom(_ roomID: String) async -> [String]? {
        guard let list = await AppStoreAPI.room(roomID, country: country) else { return nil }
        merge(list, full: false)
        return list.map(\.id)
    }

    /// App Store search, games only.
    func searchAppStore(_ term: String) async -> [StoreGame]? {
        guard let results = await AppStoreAPI.search(term, country: country) else { return nil }
        merge(results, full: true)
        return results.compactMap { games[$0.id] }
    }

    /// Steam on GeForce NOW search: NVIDIA's list, by name, instantly.
    func searchSteam(_ term: String) -> [StoreGame] {
        let needle = GFNCatalog.fold(term)
        guard !needle.isEmpty else { return [] }
        var ranked: [(Int, StoreGame)] = []
        for (appID, match) in gfnSteam {
            let title = match.game.key
            let rank: Int
            if title == needle { rank = 0 }
            else if title.hasPrefix(needle) { rank = 1 }
            else if title.split(separator: " ").contains(where: { $0.hasPrefix(needle) }) { rank = 2 }
            else if title.contains(needle) { rank = 3 }
            else { continue }
            let game = games[StoreGame.id(.steam, appID)] ?? StoreGame(kind: .steam, storeID: appID, name: match.game.title)
            ranked.append((rank, game))
        }
        return ranked
            .sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1.name.localizedCaseInsensitiveCompare($1.1.name) == .orderedAscending }
            .prefix(120)
            .map { $0.1 }
    }

    // MARK: - Game pages

    /// Everything a game page shows: the full App Store listing and its controller check, or
    /// Steam's description and screenshots.
    func loadDetails(_ id: String) async {
        guard let current = games[id] ?? game(id) else { return }
        switch current.kind {
        case .appStore:
            if current.details == nil || !current.hasDetails,
               let found = await AppStoreAPI.lookup(ids: [current.storeID], country: country) {
                merge(found, full: true)
            }
            if (games[id]?.controller ?? .unknown) == .unknown {
                requestChecks([current.storeID], priority: true)
            }
        case .steam:
            guard !steamDetailsLoaded.contains(current.storeID),
                  let details = await SteamAPI.details(appID: current.storeID, country: country) else { return }
            steamDetailsLoaded.insert(current.storeID)
            var game = games[id] ?? current
            game.details = details.description
            game.screenshots = details.screenshots
            if game.developer.isEmpty { game.developer = details.developers.first ?? "" }
            games[id] = game
        }
    }

    // MARK: - Lookups

    private func requestLookups(_ ids: [Int]) {
        let now = Date()
        let needed = ids.filter { id in
            if notInStore.contains(id) || lookingUp.contains(id) || lookupQueued.contains(id) { return false }
            guard let game = games[StoreGame.id(.appStore, id)], game.hasDetails,
                  let fetched = appFetchedAt[id] else { return true }
            return now.timeIntervalSince(fetched) > Self.day
        }
        guard !needed.isEmpty else { return }
        lookupQueue += needed
        lookupQueued.formUnion(needed)
        guard !lookupRunning else { return }
        lookupRunning = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000)
            await runLookups()
        }
    }

    private func runLookups() async {
        while !lookupQueue.isEmpty {
            let batch = Array(lookupQueue.prefix(100))
            lookupQueue.removeFirst(batch.count)
            lookupQueued.subtract(batch)
            lookingUp.formUnion(batch)
            let found = await AppStoreAPI.lookup(ids: batch, country: country)
            lookingUp.subtract(batch)
            guard let found else { continue }
            merge(found, full: true)
            let returned = Set(found.map(\.storeID))
            for id in batch where !returned.contains(id) { notInStore.insert(id) }
        }
        lookupRunning = false
        scheduleSave()
    }

    /// Puts games into `games`. Full results (lookups, Steam) replace what's there but keep the
    /// marks; partial ones (chart entries, Apple's shelves) only fill gaps.
    private func merge(_ incoming: [StoreGame], full: Bool) {
        guard !incoming.isEmpty else { return }
        var updated = games
        let now = Date()
        for var game in incoming {
            if let existing = updated[game.id] {
                if full {
                    game.controller = existing.controller
                    game.madeForDuo = existing.madeForDuo
                    game.isArcade = game.isArcade || (existing.isArcade && game.price == nil)
                    if game.summary == nil { game.summary = existing.summary }
                } else {
                    var kept = existing
                    if kept.bundleID.isEmpty { kept.bundleID = game.bundleID }
                    if kept.developer.isEmpty { kept.developer = game.developer }
                    if kept.iconURL == nil { kept.iconURL = game.iconURL }
                    if kept.price == nil && !kept.isArcade {
                        kept.price = game.price
                        kept.formattedPrice = game.formattedPrice
                        kept.currency = game.currency
                    }
                    if kept.rating == nil {
                        kept.rating = game.rating
                        kept.ratingCount = game.ratingCount
                    }
                    if kept.releaseDate == nil { kept.releaseDate = game.releaseDate }
                    if kept.summary == nil { kept.summary = game.summary }
                    kept.isArcade = kept.isArcade || game.isArcade
                    game = kept
                }
            }
            if game.kind == .appStore {
                decorate(&game)
                if full && game.hasDetails {
                    appFetchedAt[game.storeID] = now
                    notePrice(game)
                }
            }
            updated[game.id] = game
        }
        games = updated
    }

    /// Controller and iPhone Duo marks for an App Store game.
    private func decorate(_ game: inout StoreGame) {
        if controllerListIDs.contains(game.storeID) {
            game.controller = .full
        } else if let mark = marks[game.storeID], Date().timeIntervalSince(mark.checkedAt) < Self.markLifetime {
            game.controller = mark.controller ? .full : .none
        }
        if duoListIDs.contains(game.storeID) { game.madeForDuo = true }
    }

    /// Price Drops: a lower price than last time DuoHome saw this game.
    private func notePrice(_ game: StoreGame) {
        guard !game.isArcade, let price = game.price else { return }
        let now = Date()
        if var record = prices[game.storeID] {
            if price < record.price - 0.001 {
                record.previous = record.price
                record.droppedAt = now
            } else if price > record.price + 0.001 {
                record.previous = nil
                record.droppedAt = nil
            }
            record.price = price
            record.seenAt = now
            prices[game.storeID] = record
        } else {
            prices[game.storeID] = PriceRecord(price: price, seenAt: now, previous: nil, droppedAt: nil)
        }
    }

    // MARK: - Controller checks

    private func requestChecks(_ ids: [Int], priority: Bool) {
        let needed = ids.filter { needsCheck($0) && !checking.contains($0) && (failedChecks[$0] ?? 0) < 2 }
        guard !needed.isEmpty else { return }
        if priority {
            let set = Set(needed)
            checkQueue.removeAll { set.contains($0) }
            checkQueue.insert(contentsOf: needed, at: 0)
        } else {
            let queued = Set(checkQueue)
            checkQueue += needed.filter { !queued.contains($0) }
        }
        pumpChecks()
    }

    private func needsCheck(_ id: Int) -> Bool {
        if controllerListIDs.contains(id) || notInStore.contains(id) { return false }
        if let mark = marks[id], Date().timeIntervalSince(mark.checkedAt) < Self.markLifetime { return false }
        return true
    }

    private func pumpChecks() {
        while checking.count < Self.maxChecks, !checkQueue.isEmpty {
            let id = checkQueue.removeFirst()
            guard needsCheck(id) else { continue }
            checking.insert(id)
            let cc = country
            Task { @MainActor in
                let result = await AppStoreAPI.hasController(trackID: id, country: cc)
                checking.remove(id)
                if let result {
                    marks[id] = Mark(controller: result, checkedAt: Date())
                    let key = StoreGame.id(.appStore, id)
                    if var game = games[key] {
                        game.controller = result ? .full : .none
                        games[key] = game
                    }
                    scheduleSave()
                } else {
                    failedChecks[id, default: 0] += 1
                }
                pumpChecks()
            }
        }
        let count = checkQueue.count + checking.count
        if pendingChecks != count { pendingChecks = count }
    }

    // MARK: - Wishlist

    /// Adds or removes a game. Returns true if it's on the Wishlist now.
    @discardableResult
    func toggleWishlist(_ game: StoreGame) -> Bool {
        if let index = wishlist.firstIndex(where: { $0.id == game.id }) {
            wishlist.remove(at: index)
            SyncLedger.shared.remove(.wishlist, game.id)
            saveWishlist()
            return false
        }
        let latest = games[game.id] ?? game
        wishlist.insert(WishlistEntry(game: latest, addedAt: Date(), lastPrice: latest.price, dropFrom: nil, droppedAt: nil), at: 0)
        SyncLedger.shared.touch(.wishlist, game.id)
        saveWishlist()
        return true
    }

    /// Once a day: the Wishlist's prices, looked up again. Returns a line for each drop.
    func checkWishlistIfDue() async -> [String] {
        let key = "store.wishlistCheckedAt"
        let last = UserDefaults.standard.object(forKey: key) as? Date ?? .distantPast
        guard !wishlist.isEmpty, Date().timeIntervalSince(last) > Self.day else { return [] }
        let cc = country
        let appIDs = wishlist.filter { $0.game.kind == .appStore }.map(\.game.storeID)
        let steamIDs = wishlist.filter { $0.game.kind == .steam }.map(\.game.storeID)
        var latest: [String: StoreGame] = [:]
        var answered = false
        for start in stride(from: 0, to: appIDs.count, by: 100) {
            if let found = await AppStoreAPI.lookup(ids: Array(appIDs[start..<min(start + 100, appIDs.count)]), country: cc) {
                answered = true
                merge(found, full: true)
                for game in found { latest[game.id] = games[game.id] ?? game }
            }
        }
        for start in stride(from: 0, to: steamIDs.count, by: SteamAPI.batchSize) {
            let batch = Array(steamIDs[start..<min(start + SteamAPI.batchSize, steamIDs.count)])
            if let found = await SteamAPI.items(appIDs: batch, country: cc, tags: [:]) {
                answered = true
                for var game in found {
                    if let existing = games[game.id] {
                        game.genres = existing.genres
                        game.tags = existing.tags.isEmpty ? game.tags : existing.tags
                    }
                    latest[game.id] = game
                    games[game.id] = game
                }
            }
        }
        guard answered else { return [] }
        UserDefaults.standard.set(Date(), forKey: key)
        var messages: [String] = []
        var updated = wishlist
        for index in updated.indices {
            guard let game = latest[updated[index].id] else { continue }
            let entry = updated[index]
            if let price = game.price, let before = entry.lastPrice {
                if price < before - 0.001 {
                    updated[index].dropFrom = before
                    updated[index].droppedAt = Date()
                    let now = game.priceLabel ?? StoreFormat.money(price, currency: game.currency)
                    let was = StoreFormat.money(before, currency: game.currency)
                    messages.append("Price drop: \(game.name) is now \(now) (was \(was))")
                } else if price > before + 0.001 {
                    updated[index].dropFrom = nil
                    updated[index].droppedAt = nil
                }
            }
            updated[index].lastPrice = game.price ?? entry.lastPrice
            updated[index].game = game
        }
        wishlist = updated
        saveWishlist()
        return messages
    }

    // MARK: - Steam account

    func loadOwned(force: Bool) async {
        guard StoreSettings.hasSteamAccount else {
            if !ownedSteam.isEmpty { ownedSteam = [] }
            return
        }
        let defaults = UserDefaults.standard
        if !force, let date = defaults.object(forKey: "store.ownedAt") as? Date, Date().timeIntervalSince(date) < Self.day,
           let saved = defaults.array(forKey: "store.owned") as? [Int] {
            ownedSteam = Set(saved)
            return
        }
        guard let owned = await SteamAPI.ownedGames(steamID: StoreSettings.steamID, key: StoreSettings.steamAPIKey) else { return }
        ownedSteam = owned
        defaults.set(Array(owned), forKey: "store.owned")
        defaults.set(Date(), forKey: "store.ownedAt")
        if !steamRowsBase.isEmpty { buildSteamRows() }
    }

    /// Settings › Store › Steam account: looks the library up now. Returns how many games.
    func refreshOwned() async -> Int? {
        UserDefaults.standard.removeObject(forKey: "store.ownedAt")
        guard StoreSettings.hasSteamAccount else {
            ownedSteam = []
            if !steamRowsBase.isEmpty { buildSteamRows() }
            return nil
        }
        guard let owned = await SteamAPI.ownedGames(steamID: StoreSettings.steamID, key: StoreSettings.steamAPIKey) else { return nil }
        ownedSteam = owned
        UserDefaults.standard.set(Array(owned), forKey: "store.owned")
        UserDefaults.standard.set(Date(), forKey: "store.ownedAt")
        if !steamRowsBase.isEmpty { buildSteamRows() }
        return owned.count
    }

    // MARK: - Resetting

    /// Settings › Store › Clear the store caches (the Wishlist and New on GeForce NOW's dates stay).
    func clearCaches() {
        saveTask?.cancel()
        try? FileManager.default.removeItem(at: Self.cacheDirectory)
        try? FileManager.default.createDirectory(at: Self.cacheDirectory, withIntermediateDirectories: true)
        games = [:]
        marks = [:]
        appFetchedAt = [:]
        notInStore = []
        failedChecks = [:]
        checkQueue = []
        lookupQueue = []
        lookupQueued = []
        controllerListIDs = []
        duoListIDs = []
        appRowsBase = []
        steamRowsBase = []
        listsFetchedAt = nil
        steamFetchedAt = nil
        preparedRows = []
        steamDetailsLoaded = []
        appState = .idle
        steamState = .idle
        pendingChecks = checking.count
    }

    /// The country changed: prices and charts are per country.
    func countryChanged() {
        clearCaches()
        prices = [:]
        savePrices()
    }

    // MARK: - New on GeForce NOW

    private func noteSeen(_ ids: Set<Int>) {
        let now = Date()
        if seen.firstSeen.isEmpty {
            // The first visit is the baseline: nothing is "new" yet.
            seen = SeenRecord(baseline: now, firstSeen: Dictionary(uniqueKeysWithValues: ids.map { (String($0), now) }))
        } else {
            for id in ids where seen.firstSeen[String(id)] == nil { seen.firstSeen[String(id)] = now }
        }
        Self.write(seen, to: Self.supportDirectory.appendingPathComponent("gfn-seen-v1.json"))
    }

    // MARK: - Disk

    private static var cacheDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Store", isDirectory: true)
    }

    private static var supportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DuoHome", isDirectory: true)
            .appendingPathComponent("Store", isDirectory: true)
    }

    private struct AppCache: Codable {
        var country: String
        var games: [StoreGame]
        var fetchedAt: [String: Date]
        var marks: [String: Mark]
        var controllerList: [Int]
        var duoList: [Int]
        var rows: [CachedRow]
        var rowsFetchedAt: Date?
    }

    private struct CachedRow: Codable {
        var id: String
        var title: String
        var gameIDs: [String]
        var roomID: String?
        var chartGenre: Int?
        var loaded: Bool
        var gamesOnly: Bool
        var orderName: String
    }

    private struct SteamCache: Codable {
        var country: String
        var fetchedAt: Date
        var games: [StoreGame]
    }

    private func loadDisk() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.cacheDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: Self.supportDirectory, withIntermediateDirectories: true)
        if let list: [WishlistEntry] = Self.read(Self.supportDirectory.appendingPathComponent("wishlist-v1.json")) {
            wishlist = list
        }
        if let record: SeenRecord = Self.read(Self.supportDirectory.appendingPathComponent("gfn-seen-v1.json")) {
            seen = record
        }
        if let saved: [String: PriceRecord] = Self.read(Self.cacheDirectory.appendingPathComponent("prices-v1.json")) {
            prices = Dictionary(uniqueKeysWithValues: saved.compactMap { key, value in Int(key).map { ($0, value) } })
        }
        guard let cache: AppCache = Self.read(Self.cacheDirectory.appendingPathComponent("appstore-v1.json")),
              cache.country == country else { return }
        marks = Dictionary(uniqueKeysWithValues: cache.marks.compactMap { key, value in Int(key).map { ($0, value) } })
        appFetchedAt = Dictionary(uniqueKeysWithValues: cache.fetchedAt.compactMap { key, value in Int(key).map { ($0, value) } })
        controllerListIDs = Set(cache.controllerList)
        duoListIDs = Set(cache.duoList)
        var loaded: [String: StoreGame] = [:]
        for var game in cache.games {
            decorate(&game)
            loaded[game.id] = game
        }
        games = loaded
        appRowsBase = cache.rows.map {
            StoreRow(id: $0.id, title: $0.title, kind: .appStore, gameIDs: $0.gameIDs, roomID: $0.roomID,
                     chartGenre: $0.chartGenre, loaded: $0.loaded, gamesOnly: $0.gamesOnly, orderName: $0.orderName)
        }
        listsFetchedAt = cache.rowsFetchedAt
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            saveAppStore()
            savePrices()
        }
    }

    private func saveAppStore() {
        // Long descriptions and screenshots aren't kept; a game's page looks them up again.
        let list = games.values.filter { $0.kind == .appStore }.map { game -> StoreGame in
            var slim = game
            slim.details = nil
            slim.screenshots = []
            return slim
        }
        let cache = AppCache(
            country: country,
            games: list,
            fetchedAt: Dictionary(uniqueKeysWithValues: appFetchedAt.map { (String($0.key), $0.value) }),
            marks: Dictionary(uniqueKeysWithValues: marks.map { (String($0.key), $0.value) }),
            controllerList: Array(controllerListIDs),
            duoList: Array(duoListIDs),
            rows: appRowsBase.map {
                CachedRow(id: $0.id, title: $0.title, gameIDs: $0.gameIDs, roomID: $0.roomID, chartGenre: $0.chartGenre,
                          loaded: $0.loaded, gamesOnly: $0.gamesOnly, orderName: $0.orderName)
            },
            rowsFetchedAt: listsFetchedAt
        )
        Self.writeInBackground(cache, to: Self.cacheDirectory.appendingPathComponent("appstore-v1.json"))
    }

    private func savePrices() {
        let saved = Dictionary(uniqueKeysWithValues: prices.map { (String($0.key), $0.value) })
        Self.writeInBackground(saved, to: Self.cacheDirectory.appendingPathComponent("prices-v1.json"))
    }

    private func saveWishlist() {
        Self.write(wishlist, to: Self.supportDirectory.appendingPathComponent("wishlist-v1.json"))
    }

    private static func readSteamCache(country: String) -> SteamCache? {
        guard let cache: SteamCache = read(cacheDirectory.appendingPathComponent("steam-v1.json")),
              cache.country == country, Date().timeIntervalSince(cache.fetchedAt) < day else { return nil }
        return cache
    }

    private static func writeSteamCache(_ list: [StoreGame], country: String) {
        writeInBackground(SteamCache(country: country, fetchedAt: Date(), games: list),
                          to: cacheDirectory.appendingPathComponent("steam-v1.json"))
    }

    /// Steam's tag names, kept for a week.
    private static func loadTagNames() async -> [Int: String] {
        let url = cacheDirectory.appendingPathComponent("steam-tags-v1.json")
        let age = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)
            .map { Date().timeIntervalSince($0) } ?? .infinity
        let cached: [String: String]? = read(url)
        if let cached, age < 7 * day {
            return Dictionary(uniqueKeysWithValues: cached.compactMap { key, value in Int(key).map { ($0, value) } })
        }
        if let fresh = await SteamAPI.tagNames(), !fresh.isEmpty {
            write(Dictionary(uniqueKeysWithValues: fresh.map { (String($0.key), $0.value) }), to: url)
            return fresh
        }
        return Dictionary(uniqueKeysWithValues: (cached ?? [:]).compactMap { key, value in Int(key).map { ($0, value) } })
    }

    nonisolated private static func read<T: Decodable>(_ url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(T.self, from: data)
    }

    nonisolated private static func write<T: Encodable>(_ value: T, to url: URL) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }

    nonisolated private static func writeInBackground<T: Encodable>(_ value: T, to url: URL) {
        Task.detached(priority: .utility) {
            write(value, to: url)
        }
    }

    // MARK: - Helpers

    /// "app:805603214" → 805603214.
    nonisolated static func appID(_ id: String) -> Int? {
        guard id.hasPrefix("app:") else { return nil }
        return Int(id.dropFirst(4))
    }

    nonisolated static func slug(_ text: String) -> String {
        text.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
    }
}
