import Foundation

/// One store's copy of a game on GeForce NOW. Its ID is the store copy's GeForce NOW ID (the
/// `cmsId` GeForce NOW's own apps launch games with).
struct GFNVariant: Hashable, Codable {
    let id: String
    let store: String
    let available: Bool
    /// Steam copies: the game's Steam app ID, from the list's `steamUrl` (the Store tab matches
    /// GeForce NOW games to Steam's store with it).
    var steamAppID: Int? = nil
}

/// A game in GeForce NOW's catalog, with its store copies.
struct GFNGame: Identifiable, Hashable, Codable {
    /// The preferred store copy's ID (see `preferred`).
    let id: String
    /// The game's GeForce NOW game-id (a UUID; `parentGameId` in launch links). Nil when it came
    /// from the static list, which doesn't have it.
    var appID: String? = nil
    let title: String
    let publisher: String?
    /// Steam, Epic, Xbox…
    let stores: [String]
    let genres: [String]
    /// False when every copy is under maintenance.
    let available: Bool
    /// The title folded for matching (see `GFNCatalog.fold`).
    let key: String
    /// Every store copy, in the list's order.
    let variants: [GFNVariant]

    /// The stores a game can be listed under, in the order they're picked when you haven't
    /// chosen one (Settings › Cloud's "Store to pick first" goes ahead of them all).
    static let storeOrder = ["Steam", "EA app", "Epic", "Ubisoft Connect", "GOG"]

    /// The copy to use when adding a game: your first-choice store, then `storeOrder`; available
    /// copies before ones under maintenance.
    static func preferred(_ variants: [GFNVariant]) -> GFNVariant? {
        let first = UserDefaults.standard.string(forKey: "cloud.firstStore") ?? "Steam"
        func rank(_ variant: GFNVariant) -> Int {
            let index = variant.store == first ? -1 : (storeOrder.firstIndex(of: variant.store) ?? storeOrder.count)
            return (variant.available ? 0 : 100) + index
        }
        return variants.min { rank($0) < rank($1) }
    }

    /// NVIDIA's list still says Origin for EA's store.
    static func storeName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed.lowercased() {
        case "": return "GeForce NOW"
        case "origin", "ea", "ea app": return "EA app"
        default: return trimmed
        }
    }

    var subtitle: String {
        if !stores.isEmpty { return stores.prefix(3).joined(separator: " · ") }
        return publisher ?? "GeForce NOW"
    }
}

/// NVIDIA's public list of GeForce NOW games (static.nvidiagrid.net, the JSON behind
/// nvidia.com's game search): one entry per store copy, with its ID. It has no game-ids, and it
/// misses some newer games, so Add › Cloud also takes any name you type. Cached for 12 hours.
///
/// (GeForce NOW's GraphQL catalog, which has game-ids, refuses requests without a GeForce NOW
/// sign-in as of Dec 2026, so DuoHome doesn't use it.)
@MainActor
final class GFNCatalog: ObservableObject {
    static let shared = GFNCatalog()

    enum State: Equatable {
        case idle, loading, ready, failed
    }

    @Published private(set) var games: [GFNGame] = []
    @Published private(set) var state: State = .idle

    private static let listURL = URL(string: "https://static.nvidiagrid.net/supported-public-game-list/locales/gfnpc-en-US.json")!
    private static let maxAge: TimeInterval = 12 * 3600

    /// The merged catalog, as DuoHome's own JSON.
    private static var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("gfn-catalog-v4.json")
    }

    /// Where the list came from, for Settings › Cloud.
    @Published private(set) var source = ""

    private init() {}

    /// Loads the list once per launch: from the cache when it's fresh, otherwise from NVIDIA,
    /// falling back to an old cache.
    func load() async {
        guard state == .idle || state == .failed else { return }
        state = .loading
        let cacheURL = Self.cacheURL
        let cached: [GFNGame]? = {
            guard let data = try? Data(contentsOf: cacheURL) else { return nil }
            return try? JSONDecoder().decode([GFNGame].self, from: data)
        }()
        let cacheAge: TimeInterval = {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: cacheURL.path),
                  let modified = attributes[.modificationDate] as? Date else { return .infinity }
            return Date().timeIntervalSince(modified)
        }()

        if let cached, !cached.isEmpty, cacheAge < Self.maxAge {
            finish(cached, source: "NVIDIA's game list (saved)")
        } else if let fresh = await Self.fetchStaticList(), !fresh.isEmpty {
            Self.save(fresh, to: cacheURL)
            finish(fresh, source: "NVIDIA's game list")
        } else if let cached, !cached.isEmpty {
            finish(cached, source: "NVIDIA's game list (saved, older)")
        } else {
            state = .failed
        }
    }

    private func finish(_ list: [GFNGame], source: String) {
        games = list
        self.source = source
        state = .ready
    }

    nonisolated private static func save(_ list: [GFNGame], to url: URL) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        try? data.write(to: url, options: .atomic)
    }

    // MARK: Static list

    nonisolated private static func fetchStaticList() async -> [GFNGame]? {
        guard let (data, response) = try? await URLSession.shared.data(from: listURL),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        let parsed = parse(data)
        return parsed.isEmpty ? nil : parsed
    }

    /// Best matches first: exact title, then titles that start with it, then any word that does,
    /// then anywhere in the title.
    func search(_ query: String, limit: Int = 60) -> [GFNGame] {
        let needle = Self.fold(query)
        guard !needle.isEmpty else { return [] }
        var ranked: [(Int, GFNGame)] = []
        for game in games {
            let title = game.key
            let rank: Int
            if title == needle {
                rank = 0
            } else if title.hasPrefix(needle) {
                rank = 1
            } else if title.split(separator: " ").contains(where: { $0.hasPrefix(needle) }) {
                rank = 2
            } else if title.contains(needle) {
                rank = 3
            } else {
                continue
            }
            ranked.append((rank, game))
        }
        return ranked
            .sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1.title.localizedCaseInsensitiveCompare($1.1.title) == .orderedAscending }
            .prefix(limit)
            .map { $0.1 }
    }

    // MARK: Parsing

    private struct Entry: Decodable {
        let id: FlexibleID?
        let title: String?
        let store: String?
        let publisher: String?
        let genres: [String]?
        let status: String?
        /// "https://store.steampowered.com/app/<id>" for Steam copies, empty for the rest.
        let steamUrl: String?
    }

    /// IDs have been numbers; accept strings too.
    private struct FlexibleID: Decodable {
        let value: String

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let number = try? container.decode(Int.self) {
                value = String(number)
            } else {
                value = try container.decode(String.self)
            }
        }
    }

    /// The static list: one entry per store copy, which become each game's variants.
    nonisolated private static func parse(_ data: Data) -> [GFNGame] {
        guard let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        var order: [String] = []
        var grouped: [String: (title: String, publisher: String?, genres: [String], variants: [GFNVariant])] = [:]
        for entry in entries {
            guard let title = entry.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty,
                  let id = entry.id?.value else { continue }
            let key = fold(title)
            let available = (entry.status ?? "AVAILABLE").uppercased() == "AVAILABLE"
            let store = entry.store?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let variant = GFNVariant(id: id, store: GFNGame.storeName(store), available: available,
                                     steamAppID: steamAppID(from: entry.steamUrl))
            if var group = grouped[key] {
                group.variants.append(variant)
                if group.publisher == nil { group.publisher = entry.publisher }
                if group.genres.isEmpty { group.genres = entry.genres ?? [] }
                grouped[key] = group
            } else {
                order.append(key)
                grouped[key] = (title, entry.publisher, entry.genres ?? [], [variant])
            }
        }
        return order.compactMap { key in
            guard let group = grouped[key], let best = GFNGame.preferred(group.variants) else { return nil }
            var stores: [String] = []
            for variant in group.variants where !stores.contains(variant.store) { stores.append(variant.store) }
            return GFNGame(id: best.id, appID: nil, title: group.title, publisher: group.publisher, stores: stores,
                           genres: group.genres, available: group.variants.contains { $0.available },
                           key: key, variants: group.variants)
        }
    }

    /// The app ID in a Steam store address ("https://store.steampowered.com/app/1358020").
    nonisolated static func steamAppID(from url: String?) -> Int? {
        guard let url, let range = url.range(of: "/app/") else { return nil }
        let digits = url[range.upperBound...].prefix { $0.isNumber }
        return Int(digits)
    }

    /// The list's entry for a game, by name.
    func game(named name: String) -> GFNGame? {
        let key = Self.fold(name)
        guard !key.isEmpty else { return nil }
        return games.first { $0.key == key }
    }

    /// Lowercased, without accents or punctuation, for matching ("Marvel’s Spider-Man" →
    /// "marvels spiderman").
    nonisolated static func fold(_ text: String) -> String {
        let lowered = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        let kept = lowered.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }
        return String(String.UnicodeScalarView(kept))
            .split(separator: " ")
            .joined(separator: " ")
    }
}
