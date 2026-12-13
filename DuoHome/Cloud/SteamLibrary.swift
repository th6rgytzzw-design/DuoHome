import Combine
import Foundation

/// Your Steam library in Cloud (Phase 16b): the games you own that are on GeForce NOW, matched
/// to NVIDIA's list by Steam app ID (as the Store does), added as Cloud tiles on their Steam copy
/// in one go. With Keep it in sync on, games you buy later are added once a day. Steam's own hours
/// (`playtime_forever`, which counts PC play too) show on Cloud tiles next to DuoHome's.
///
/// Uses the SteamID and Web API key from Settings › Store. Kept in
/// Application Support/DuoHome/steam-library.json (backups include it).
@MainActor
final class SteamLibrary: ObservableObject {
    static let shared = SteamLibrary()

    enum Status: Equatable {
        case notSetUp
        case idle
        case loading
        case ready
        case failed(String)
    }

    /// A game you own that's on GeForce NOW.
    struct Candidate: Identifiable, Equatable {
        let owned: SteamAPI.OwnedGame
        let game: GFNGame
        let variant: GFNVariant
        /// Already a Cloud tile.
        let added: Bool

        var id: Int { owned.appID }
        var name: String { game.title }
    }

    @Published private(set) var games: [SteamAPI.OwnedGame] = []
    @Published private(set) var fetchedAt: Date?
    @Published private(set) var status: Status

    /// Add games you buy later (once a day). Off to start.
    @Published var keepInSync: Bool {
        didSet {
            UserDefaults.standard.set(keepInSync, forKey: Keys.keepInSync)
            // From now on: what you own today is the starting point, not something to add.
            if keepInSync && stored.knownSince == nil && !games.isEmpty { markAllKnown() }
        }
    }

    /// Asks the root to show the Steam library screen (from Settings or Add).
    let openRequests = PassthroughSubject<Void, Never>()

    private enum Keys {
        static let keepInSync = "steamLibrary.keepInSync"
    }

    private struct Stored: Codable {
        var games: [SteamAPI.OwnedGame] = []
        var fetchedAt: Date?
        /// Steam app IDs you owned when the library was last looked at for new games, so Keep it
        /// in sync only adds games bought after that (not ones you chose to leave out).
        var known: [Int] = []
        var knownSince: Date?
        var lastSyncCheck: Date?
    }

    private var stored = Stored()
    private var byAppID: [Int: SteamAPI.OwnedGame] = [:]

    static var fileURL: URL {
        BackupPaths.support.appendingPathComponent("steam-library.json")
    }

    private init() {
        keepInSync = UserDefaults.standard.bool(forKey: Keys.keepInSync)
        status = StoreSettings.hasSteamAccount ? .idle : .notSetUp
        load()
    }

    // MARK: Looking things up

    /// Your Steam hours for a game, in minutes.
    func minutes(appID: Int) -> Int? {
        byAppID[appID]?.minutes
    }

    /// Steam's hours for a Cloud tile, when it's played on its Steam copy.
    func minutes(for item: LauncherItem) -> Int? {
        guard item.category == .cloud, let appID = steamAppID(for: item) else { return nil }
        guard let minutes = minutes(appID: appID), minutes > 0 else { return nil }
        return minutes
    }

    /// A Cloud tile's Steam app ID: saved on the tile, or found through its store copy in
    /// NVIDIA's list.
    func steamAppID(for item: LauncherItem) -> Int? {
        if let id = item.steamAppID { return id }
        guard !item.cloudCmsID.isEmpty else { return nil }
        for game in GFNCatalog.shared.games {
            if let variant = game.variants.first(where: { $0.id == item.cloudCmsID }) { return variant.steamAppID }
        }
        return nil
    }

    /// The games you own that are on GeForce NOW, A–Z, with the ones already in Cloud marked.
    func candidates(in store: LibraryStore) -> [Candidate] {
        let catalog = GFNCatalog.shared
        guard catalog.state == .ready || !catalog.games.isEmpty else { return [] }

        // Steam copies in NVIDIA's list, by app ID; and by name for copies without one.
        var bySteamID: [Int: (GFNGame, GFNVariant)] = [:]
        var byName: [String: (GFNGame, GFNVariant)] = [:]
        for game in catalog.games {
            for variant in game.variants where variant.store == "Steam" {
                if let appID = variant.steamAppID {
                    if bySteamID[appID] == nil { bySteamID[appID] = (game, variant) }
                } else if byName[game.key] == nil {
                    byName[game.key] = (game, variant)
                }
            }
        }

        let cloudTiles = store.items.filter { $0.category == .cloud }
        let tileSteamIDs = Set(cloudTiles.compactMap { $0.steamAppID })
        let tileCopies = Set(cloudTiles.map(\.cloudCmsID).filter { !$0.isEmpty })
        let tileNames = Set(cloudTiles.map { GFNCatalog.fold($0.name) })

        var result: [Candidate] = []
        var seen = Set<Int>()
        for owned in games where !seen.contains(owned.appID) {
            guard let match = bySteamID[owned.appID] ?? byName[GFNCatalog.fold(owned.name)] else { continue }
            seen.insert(owned.appID)
            let added = tileSteamIDs.contains(owned.appID) || tileCopies.contains(match.1.id)
                || tileNames.contains(match.0.key)
            result.append(Candidate(owned: owned, game: match.0, variant: match.1, added: added))
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: Loading

    /// Asks Steam for your games (and hours). Returns false if Steam said no.
    @discardableResult
    func refresh() async -> Bool {
        guard StoreSettings.hasSteamAccount else {
            status = .notSetUp
            return false
        }
        status = .loading
        guard let owned = await SteamAPI.ownedGamesDetailed(steamID: StoreSettings.steamID, key: StoreSettings.steamAPIKey) else {
            status = .failed("Steam didn't share your games. Check the SteamID and key in Settings › Store, and that your game details are public in Steam's privacy settings.")
            return false
        }
        games = owned
        fetchedAt = Date()
        stored.games = owned
        stored.fetchedAt = fetchedAt
        index()
        save()
        status = .ready
        return true
    }

    /// Loads Steam's list if it's never been loaded or is over 12 hours old.
    func refreshIfStale() async {
        if let fetchedAt, Date().timeIntervalSince(fetchedAt) < 12 * 3600, !games.isEmpty {
            if status == .idle || status == .loading { status = .ready }
            return
        }
        await refresh()
    }

    // MARK: Adding

    /// Adds games as Cloud tiles on their Steam copy, so they start in one press. Art from
    /// SteamGridDB fills in afterwards. Returns how many were added.
    @discardableResult
    func add(_ chosen: [Candidate], to store: LibraryStore) -> [LauncherItem] {
        let fresh = chosen.filter { !$0.added }
        var items: [LauncherItem] = []
        for candidate in fresh {
            var item = LauncherItem(name: candidate.game.title, category: .cloud, method: .cloudGear, target: "")
            item.cloudCmsID = candidate.variant.id
            item.cloudStore = candidate.variant.store
            item.steamAppID = candidate.owned.appID
            if let gameID = candidate.game.appID { item.cloudGameID = gameID }
            items.append(item)
        }
        store.addMany(items)
        markAllKnown()
        fillInArt(for: items.map(\.id), store: store)
        return items
    }

    private func fillInArt(for ids: [UUID], store: LibraryStore) {
        guard !ids.isEmpty else { return }
        Task { @MainActor in
            for id in ids {
                await ArtFetcher.shared.fillIn(id, store: store)
            }
        }
    }

    /// Once a day: Steam's hours again, Cloud tiles' Steam app IDs filled in, and (with Keep it in
    /// sync) games bought since last time added. Returns the names of games it added.
    func dailyCheck(store: LibraryStore) async -> [String] {
        guard StoreSettings.hasSteamAccount else {
            status = .notSetUp
            return []
        }
        if let last = stored.lastSyncCheck, Date().timeIntervalSince(last) < 20 * 3600 { return [] }
        guard await refresh() else { return [] }
        stored.lastSyncCheck = Date()
        await GFNCatalog.shared.load()
        fillSteamIDs(in: store)

        var added: [LauncherItem] = []
        if keepInSync {
            if stored.knownSince == nil {
                // The first look: what you own now is the starting point.
                markAllKnown()
            } else {
                let known = Set(stored.known)
                let new = candidates(in: store).filter { !$0.added && !known.contains($0.owned.appID) }
                added = add(new, to: store)
            }
        }
        save()
        return added.map(\.name)
    }

    /// Cloud tiles on a Steam copy get its app ID saved, for their hours and art.
    func fillSteamIDs(in store: LibraryStore) {
        guard !GFNCatalog.shared.games.isEmpty else { return }
        for item in store.items where item.category == .cloud && item.steamAppID == nil {
            if let appID = steamAppID(for: item) {
                store.modify(item.id) { $0.steamAppID = appID }
            }
        }
    }

    private func markAllKnown() {
        stored.known = games.map(\.appID)
        stored.knownSince = Date()
        save()
    }

    // MARK: Disk

    private func index() {
        var map: [Int: SteamAPI.OwnedGame] = [:]
        for game in games { map[game.appID] = game }
        byAppID = map
    }

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: Self.fileURL),
              let saved = try? decoder.decode(Stored.self, from: data) else { return }
        stored = saved
        games = saved.games
        fetchedAt = saved.fetchedAt
        index()
        if StoreSettings.hasSteamAccount && !games.isEmpty { status = .ready }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(stored) else { return }
        try? FileManager.default.createDirectory(at: BackupPaths.support, withIntermediateDirectories: true)
        try? data.write(to: Self.fileURL, options: .atomic)
    }
}
